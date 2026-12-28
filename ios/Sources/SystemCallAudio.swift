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
    static let activated = Notification.Name("dev.pam.calls.audioActivated")
    static let deactivated = Notification.Name("dev.pam.calls.audioDeactivated")

    private static let lock = NSLock()
    private static var held = false

    /// CallKit activated the session and still owns it: nobody else activates it.
    static var ownsSession: Bool { lock.withLock { held } }

    /// Registers the observers once per process, when the modules load: an
    /// answered call activates the session before anything else runs.
    static func observe() { _ = observers }

    private static let observers: [NSObjectProtocol] = [
        NotificationCenter.default.addObserver(forName: activated, object: nil, queue: nil) { didActivate(session($0)) },
        NotificationCenter.default.addObserver(forName: deactivated, object: nil, queue: nil) { didDeactivate(session($0)) },
    ]

    private static func didActivate(_ system: AVAudioSession) {
        lock.withLock { held = true }
        let session = RTCAudioSession.sharedInstance()
        session.audioSessionDidActivate(system)
        // Off and on again: the only way to make WebRTC restart an audio unit it believes is running.
        // "On" comes first because the first change of a process is compared with "off" and would be lost.
        session.isAudioEnabled = true
        session.useManualAudio = true
        session.isAudioEnabled = false
        session.isAudioEnabled = true
        CallAudioSession.shared.systemActivated()
    }

    private static func didDeactivate(_ system: AVAudioSession) {
        lock.withLock { held = false }
        let session = RTCAudioSession.sharedInstance()
        session.audioSessionDidDeactivate(system)
        // Back to automatic: a live stream or a call without CallKit starts its own audio.
        session.useManualAudio = false
        session.isAudioEnabled = false
    }

    private static func session(_ note: Notification) -> AVAudioSession {
        note.object as? AVAudioSession ?? .sharedInstance()
    }
}
