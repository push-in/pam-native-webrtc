import AVFoundation
import Foundation
import WebRTC

/// Follows the audio session that CallKit owns during a system call.
///
/// Once a call is reported, only `CXProviderDelegate.didActivate` makes the
/// session usable. Two things went wrong without this link:
/// - outgoing call: CallKit stops the audio unit WebRTC already started, sends
///   no interruption, and WebRTC keeps believing that it runs;
/// - answered call: `didActivate` comes before the first peer exists, and iOS
///   refuses the activation WebRTC and `CallAudio` then ask for.
/// Both left the call without a microphone and without the remote audio.
///
/// The provider lives in another plugin (`pam-native-calls`) or in the app, so
/// the link is the name of the notification, not a dependency.
enum SystemCallAudio {
    /// The person answered and the session is on its way (true), or the call ended before it came (false).
    static let answering = Notification.Name("dev.pam.calls.answering")
    static let activated = Notification.Name("dev.pam.calls.audioActivated")
    static let deactivated = Notification.Name("dev.pam.calls.audioDeactivated")
    /// The mute button of the system call screen; the object is the new state (NSNumber).
    static let muted = Notification.Name("dev.pam.calls.muted")
    /// Asks the system call screen to show the state of the app's own mute button.
    static let setMuted = Notification.Name("dev.pam.calls.setMuted")

    private static let lock = NSLock()
    private static var held = false
    private static var awaited = false
    /// Something else (a live stream) had audio when the person answered.
    private static var interrupted = false
    /// The call ended before the activation and the app has not closed it yet: audio stays off.
    private static var ending = false
    private static var systemMuted = false

    /// CallKit activated the session, or is about to: nobody else activates or deactivates it.
    static var ownsSession: Bool { lock.withLock { held || awaited } }

    /// Muted on the system call screen: no track sends sound, whatever the app asked.
    /// The app's own mute is kept apart, and a track is open only when both allow it.
    static var mutedBySystem: Bool { lock.withLock { systemMuted } }

    /// The app set its microphone. With the track open it is the person's button: turning it on
    /// lifts the system mute too, and the system screen follows. Before that it is only setup.
    static func appSetMicrophone(_ enabled: Bool, trackOpen: Bool) {
        guard trackOpen else { return }
        if enabled { lock.withLock { systemMuted = false } }
        // The provider ignores it when no system call is connected.
        NotificationCenter.default.post(name: setMuted, object: NSNumber(value: !enabled))
    }

    /// Registers the observers once per process, when the modules load: an
    /// answered call activates the session before anything else runs.
    static func observe() { _ = observers }

    private static let observers: [NSObjectProtocol] = [
        NotificationCenter.default.addObserver(forName: answering, object: nil, queue: nil) { note in
            guard let value = (note.object as? NSNumber)?.boolValue else { return }
            value ? expectActivation() : giveUp()
        },
        NotificationCenter.default.addObserver(forName: activated, object: nil, queue: nil) { didActivate(session($0)) },
        NotificationCenter.default.addObserver(forName: deactivated, object: nil, queue: nil) { didDeactivate(session($0)) },
        NotificationCenter.default.addObserver(forName: muted, object: nil, queue: nil) { note in
            guard let value = (note.object as? NSNumber)?.boolValue else { return }
            lock.withLock { systemMuted = value }
            WebRtcRuntime.refreshMicrophones()
        },
    ]

    /// WebRTC throws its audio unit away when it opens it before the activation, and nothing
    /// brings it back. In manual mode it only prepares the unit, and starts it in `didActivate`.
    private static func expectActivation() {
        let playing = WebRtcRuntime.hasMicrophones
        let (busy, waiting) = lock.withLock { () -> (Bool, Bool) in
            // With a system call active, the open microphone is its own, not a live stream's.
            if !awaited { interrupted = playing && !held && !ending }
            defer { awaited = true; systemMuted = false; ending = false }
            return (held || awaited || ending, held || awaited)
        }
        // CallKit activates the session with the category it finds when the answer is confirmed. In the
        // background iOS refuses any other one, and `didActivate` never comes.
        if !waiting { CallAudioSession.shared.prepareForAnswer() }
        if !busy { silence() }
    }

    private static func giveUp() {
        let (idle, resume) = lock.withLock { () -> (Bool, Bool) in
            defer { awaited = false }
            guard awaited && !held else { return (false, false) }
            systemMuted = false
            return (true, interrupted)
        }
        guard idle else { return }
        CallAudioSession.shared.discardAnswer()
        let session = RTCAudioSession.sharedInstance()
        // Leaving manual mode starts the audio of what is open. With nothing playing before the answer,
        // that is the call that ended: its microphones close now, and manual mode stays until it is gone.
        guard resume else {
            WebRtcRuntime.setAllMicrophones(enabled: false)
            lock.withLock { ending = true }
            if WebRtcRuntime.isEmpty { settle() }
            return
        }
        session.useManualAudio = false
        session.isAudioEnabled = true
        session.isAudioEnabled = false
    }

    /// The call that ended is closed, or something new opens: audio without CallKit works again.
    static func settle() {
        let due = lock.withLock { () -> Bool in defer { ending = false }; return ending && !held && !awaited }
        if due { RTCAudioSession.sharedInstance().useManualAudio = false }
    }

    /// "On" comes first because the first change of a process is compared with "off" and would be lost.
    private static func silence() {
        let session = RTCAudioSession.sharedInstance()
        session.isAudioEnabled = true
        session.useManualAudio = true
        session.isAudioEnabled = false
    }

    private static func didActivate(_ system: AVAudioSession) {
        let repeated = lock.withLock { () -> Bool in defer { held = true; awaited = false; ending = false }; return held }
        let session = RTCAudioSession.sharedInstance()
        // WebRTC counts activations: a second one without a deactivation would never be undone.
        if !repeated { session.audioSessionDidActivate(system) }
        // Off and on again: the only way to make WebRTC restart an audio unit it believes is running.
        silence()
        session.isAudioEnabled = true
        CallAudioSession.shared.systemActivated()
    }

    private static func didDeactivate(_ system: AVAudioSession) {
        // The next call starts unmuted, unless it is the one being answered: that mute is already its own.
        let wasHeld = lock.withLock { () -> Bool in
            defer { held = false; if !awaited { systemMuted = false } }
            return held
        }
        guard wasHeld else { return }
        let session = RTCAudioSession.sharedInstance()
        session.audioSessionDidDeactivate(system)
        // Another call was answered over this one: its activation comes next.
        if lock.withLock({ awaited }) {
            session.isAudioEnabled = false
            return
        }
        // Back to automatic: a live stream or a call without CallKit starts its own audio.
        CallAudioSession.shared.discardAnswer()
        session.useManualAudio = false
        session.isAudioEnabled = false
    }

    private static func session(_ note: Notification) -> AVAudioSession {
        note.object as? AVAudioSession ?? .sharedInstance()
    }
}
