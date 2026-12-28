import AVFoundation
import PamNative
import WebRTC
import XCTest
// Generated plugin target: PamPlugin<index>PushinbrPamNativeWebrtc (index = plugin order).
@testable import PamPlugin0PushinbrPamNativeWebrtc

/// XCTest mirror of WebRtcInstrumentedTest. Uncompiled — needs Mac validation
/// (add to the generated host's test target; run on a device for camera).
final class WebRtcTests: XCTestCase {
    private let module = WebRtcModule()
    private let audioModule = CallAudioModule()

    override func tearDown() {
        WebRtcRuntime.closeAll()
        CallAudioSession.shared.stop()
        super.tearDown()
    }

    private func call(_ target: NativeModule, _ method: String, _ values: [String: WireValue], timeout: TimeInterval = 15) -> (ok: Bool, values: [String: WireValue], message: String) {
        let done = expectation(description: method)
        var result: (Bool, [String: WireValue], String) = (false, [:], "timeout")
        target.invoke(method: method, payload: (try? WireMap.encode(values)) ?? Data()) { status, payload in
            result = (status == .success, (try? WireMap.decode(payload)) ?? [:], String(decoding: payload, as: UTF8.self))
            done.fulfill()
        }
        wait(for: [done], timeout: timeout)
        return result
    }

    private func rtc(_ method: String, _ session: String, _ values: [String: WireValue] = [:]) -> (ok: Bool, values: [String: WireValue], message: String) {
        var payload = values
        payload["sessionId"] = .text(session)
        return call(module, method, payload)
    }

    private func create(_ session: String, video: Bool) {
        let result = rtc("create", session, [
            "iceServersJson": .text("[]"), "video": .flag(video), "facing": .integer(1),
            "width": .integer(640), "height": .integer(480), "fps": .integer(15),
        ])
        XCTAssertTrue(result.ok, result.message)
    }

    /// Forwards events like a signaling server (background reader).
    private func pump(_ from: String, _ to: String, states: NSMutableArray, tracks: NSMutableArray) {
        func read() {
            var payload: [String: WireValue] = ["sessionId": .text(from)]
            module.invoke(method: "next", payload: (try? WireMap.encode(payload)) ?? Data()) { status, data in
                guard status == .success, let event = try? WireMap.decode(data) else { return }
                switch event["kind"] {
                case .integer(1)?:
                    payload = ["sessionId": .text(to), "candidate": event["candidate"]!, "sdpMid": event["sdpMid"]!, "sdpMLineIndex": event["sdpMLineIndex"]!]
                    self.module.invoke(method: "addIceCandidate", payload: (try? WireMap.encode(payload)) ?? Data()) { _, _ in }
                case .integer(2)?:
                    if case let .integer(state)? = event["state"] { states.add(state) }
                case .integer(3)?:
                    if case let .integer(track)? = event["track"] { tracks.add(track) }
                default:
                    break
                }
                read()
            }
        }
        read()
    }

    func testLoopbackCallConnectsRendersRemoteVideoAndReportsStats() throws {
        create("caller", video: true)
        create("callee", video: false)
        let callerStates = NSMutableArray()
        let calleeStates = NSMutableArray()
        let calleeTracks = NSMutableArray()
        pump("caller", "callee", states: callerStates, tracks: NSMutableArray())
        pump("callee", "caller", states: calleeStates, tracks: calleeTracks)
        let started = rtc("startLocal", "caller")
        if RTCCameraVideoCapturer.captureDevices().isEmpty { throw XCTSkip("No camera: \(started.message)") }
        XCTAssertTrue(started.ok, started.message)
        XCTAssertTrue(rtc("startLocal", "callee").ok)
        XCTAssertNotNil(WebRtcRuntime.session("caller")?.localVideo)

        let offer = rtc("createOffer", "caller")
        XCTAssertTrue(offer.ok, offer.message)
        XCTAssertEqual(offer.values["type"], .integer(1))
        XCTAssertTrue(rtc("setRemoteDescription", "callee", ["type": .integer(1), "sdp": offer.values["sdp"]!]).ok)
        let answer = rtc("createAnswer", "callee")
        XCTAssertTrue(answer.ok, answer.message)
        XCTAssertEqual(answer.values["type"], .integer(2))
        XCTAssertTrue(rtc("setRemoteDescription", "caller", ["type": .integer(2), "sdp": answer.values["sdp"]!]).ok)

        waitUntil(20) { calleeStates.contains(Int64(3)) && callerStates.contains(Int64(3)) }
        XCTAssertTrue(calleeTracks.contains(Int64(2)) && calleeTracks.contains(Int64(1)))

        let factory = RtcVideoViewFactory()
        let container = factory.create(context: nil) { _ in } as! RtcVideoContainer
        factory.update(view: container, properties: ["sessionId": .text("callee"), "track": .integer(2), "fit": .integer(2), "mirror": .flag(false)])
        waitUntil(5) { !container.renderer.isHidden }

        let stats = rtc("stats", "caller")
        XCTAssertTrue(stats.ok)
        if case let .integer(sent)? = stats.values["bytesSent"] { XCTAssertGreaterThan(sent, 0) } else { XCTFail("bytesSent") }
        XCTAssertEqual(stats.values["relayed"], .flag(false))

        XCTAssertTrue(rtc("setCamera", "caller", ["enabled": .flag(false)]).ok)
        XCTAssertFalse(WebRtcRuntime.session("caller")!.isCapturing)
        XCTAssertTrue(rtc("setCamera", "caller", ["enabled": .flag(true)]).ok)
        XCTAssertTrue(WebRtcRuntime.session("caller")!.isCapturing)
        XCTAssertTrue(rtc("setMicrophone", "caller", ["enabled": .flag(false)]).ok)

        XCTAssertTrue(rtc("close", "callee").ok)
        waitUntil(2) { container.renderer.isHidden }
        XCTAssertNil(WebRtcRuntime.session("callee"))
        XCTAssertFalse(rtc("next", "callee").ok)
        factory.release(view: container)
    }

    private func media(_ method: String, _ media: String, _ values: [String: WireValue] = [:]) -> (ok: Bool, values: [String: WireValue], message: String) {
        var payload = values
        payload["mediaId"] = .text(media)
        return call(module, method, payload)
    }

    private func createShared(_ session: String, media: String) {
        let result = rtc("create", session, ["iceServersJson": .text("[]"), "video": .flag(false), "localMediaId": .text(media)])
        XCTAssertTrue(result.ok, result.message)
    }

    /// Signals one caller/callee pair through in-process pumps and waits until both connect.
    private func connect(_ caller: String, _ callee: String) -> NSMutableArray {
        let callerStates = NSMutableArray()
        let calleeStates = NSMutableArray()
        let calleeTracks = NSMutableArray()
        pump(caller, callee, states: callerStates, tracks: NSMutableArray())
        pump(callee, caller, states: calleeStates, tracks: calleeTracks)
        XCTAssertTrue(rtc("startLocal", caller).ok)
        XCTAssertTrue(rtc("startLocal", callee).ok)
        let offer = rtc("createOffer", caller)
        XCTAssertTrue(offer.ok, offer.message)
        XCTAssertTrue(rtc("setRemoteDescription", callee, ["type": .integer(1), "sdp": offer.values["sdp"]!]).ok)
        let answer = rtc("createAnswer", callee)
        XCTAssertTrue(answer.ok, answer.message)
        XCTAssertTrue(rtc("setRemoteDescription", caller, ["type": .integer(2), "sdp": answer.values["sdp"]!]).ok)
        waitUntil(20) { calleeStates.contains(Int64(3)) && callerStates.contains(Int64(3)) }
        return calleeTracks
    }

    /// Group mesh: one capture feeds every peer (run on a device for the camera).
    func testSharedLocalMediaFeedsEveryPeerFromOneCapture() throws {
        let created = media("mediaCreate", "local", [
            "video": .flag(true), "facing": .integer(1), "width": .integer(640), "height": .integer(480), "fps": .integer(15),
        ])
        XCTAssertTrue(created.ok, created.message)
        XCTAssertFalse(rtc("create", "local").ok, "media and session ids share one namespace")
        let started = media("mediaStart", "local")
        try XCTSkipUnless(started.ok, "No camera: \(started.message)")
        XCTAssertEqual(started.values["video"], .flag(true))
        let shared = try XCTUnwrap(WebRtcRuntime.media("local"))
        let track = try XCTUnwrap(shared.videoTrack)
        XCTAssertTrue(shared.capturing)

        // One local preview bound to the stream id, before any peer exists.
        let factory = RtcVideoViewFactory()
        let preview = factory.create(context: nil) { _ in } as! RtcVideoContainer
        factory.update(view: preview, properties: ["sessionId": .text("local"), "track": .integer(1), "fit": .integer(1), "mirror": .flag(true)])
        waitUntil(5) { !preview.renderer.isHidden }

        createShared("a1", media: "local")
        createShared("a2", media: "local")
        create("b1", video: false)
        create("b2", video: false)
        let tracks1 = connect("a1", "b1")
        let tracks2 = connect("a2", "b2")
        XCTAssertTrue(tracks1.contains(Int64(2)) && tracks2.contains(Int64(2)))
        XCTAssertEqual(shared.capturerCount, 1)
        XCTAssertEqual(shared.attachedSessionIds, ["a1", "a2"])
        for id in ["a1", "a2"] {
            let session = try XCTUnwrap(WebRtcRuntime.session(id))
            waitUntil(2) { session.sharedSenderCount == 2 }
            XCTAssertTrue(session.localVideo === track)
            XCTAssertTrue(session.hasLocalAudio)
        }

        // Toggles through any peer (or the stream) apply to every peer.
        XCTAssertTrue(rtc("setCamera", "a1", ["enabled": .flag(false)]).ok)
        XCTAssertFalse(shared.capturing)
        XCTAssertFalse(WebRtcRuntime.session("a2")!.isCapturing)
        XCTAssertFalse(track.isEnabled)
        XCTAssertFalse(media("mediaSwitchCamera", "local").ok)
        let cameraOn = media("mediaSetCamera", "local", ["enabled": .flag(true)])
        XCTAssertTrue(cameraOn.ok, cameraOn.message)
        XCTAssertEqual(cameraOn.values["camera"], .flag(true))
        XCTAssertTrue(shared.capturing && track.isEnabled)
        XCTAssertTrue(rtc("setMicrophone", "a2", ["enabled": .flag(false)]).ok)
        XCTAssertEqual(shared.audioTrack?.isEnabled, false)
        XCTAssertTrue(media("mediaSetMicrophone", "local", ["enabled": .flag(true)]).ok)
        XCTAssertEqual(shared.audioTrack?.isEnabled, true)

        if RTCCameraVideoCapturer.captureDevices().count > 1 {
            let switched = media("mediaSwitchCamera", "local")
            XCTAssertTrue(switched.ok, switched.message)
            XCTAssertEqual(switched.values["facing"], .integer(2))
            XCTAssertTrue(WebRtcRuntime.session("a2")!.localVideo === track)
            let viaPeer = rtc("switchCamera", "a1")
            XCTAssertTrue(viaPeer.ok, viaPeer.message)
            XCTAssertEqual(viaPeer.values["facing"], .integer(1))
        }
        XCTAssertEqual(shared.capturerCount, 1)

        // A late joiner gets the live tracks; a leaving peer does not stop the others.
        createShared("a3", media: "local")
        XCTAssertTrue(rtc("startLocal", "a3").ok)
        XCTAssertEqual(WebRtcRuntime.session("a3")!.sharedSenderCount, 2)
        XCTAssertTrue(rtc("close", "a1").ok)
        XCTAssertEqual(shared.attachedSessionIds, ["a2", "a3"])
        XCTAssertTrue(shared.capturing)
        XCTAssertFalse(preview.renderer.isHidden)

        // Closing the stream detaches every peer and the preview; peers stay usable.
        XCTAssertTrue(media("mediaClose", "local").ok)
        XCTAssertNil(WebRtcRuntime.media("local"))
        waitUntil(2) { preview.renderer.isHidden && WebRtcRuntime.session("a2")!.sharedSenderCount == 0 }
        XCTAssertNil(WebRtcRuntime.session("a2")!.localVideo)
        XCTAssertTrue(rtc("stats", "a2").ok)
        XCTAssertFalse(media("mediaStart", "local").ok)
        XCTAssertFalse(rtc("startLocal", "a3").ok)
        factory.release(view: preview)
    }

    func testSharedPeerWithoutItsStreamFailsToStart() {
        createShared("orphan", media: "missing")
        let started = rtc("startLocal", "orphan")
        XCTAssertFalse(started.ok)
        XCTAssertTrue(started.message.contains("missing"), started.message)
    }

    func testMultipleSessionsAreIndependent() {
        create("one", video: false)
        create("two", video: false)
        XCTAssertEqual(WebRtcRuntime.sessionIds(), ["one", "two"])
        XCTAssertTrue(rtc("startLocal", "one").ok)
        XCTAssertTrue(rtc("close", "one").ok)
        XCTAssertEqual(WebRtcRuntime.sessionIds(), ["two"])
        XCTAssertTrue(rtc("startLocal", "two").ok)
        let offer = rtc("createOffer", "two")
        XCTAssertTrue(offer.ok, offer.message)
        if case let .text(sdp)? = offer.values["sdp"] { XCTAssertTrue(sdp.contains("m=audio")) } else { XCTFail("sdp") }
        XCTAssertFalse(rtc("createOffer", "missing").ok)
        XCTAssertFalse(rtc("create", "bad id!").ok)
    }

    func testRenegotiationAndIceEventsArriveThroughTheChannel() {
        create("events", video: false)
        XCTAssertTrue(rtc("startLocal", "events").ok)
        XCTAssertTrue(rtc("createOffer", "events").ok)
        var kinds: [Int64] = []
        while !kinds.contains(1) && kinds.count < 8 {
            if case let .integer(kind)? = rtc("next", "events").values["kind"] { kinds.append(kind) }
        }
        XCTAssertTrue(kinds.contains(4) && kinds.contains(5) && kinds.contains(1), "\(kinds)")
    }

    func testEventChannelBuffersReplacesAndCloses() {
        let channel = EventChannel(capacity: 2)
        for index in 0..<3 { channel.offer(["n": .integer(Int64(index))]) }
        XCTAssertEqual(channel.pendingCount, 2)
        var first: Data?
        channel.next { _, payload in first = payload }
        XCTAssertEqual((try? WireMap.decode(first ?? Data()))?["n"], .integer(1))
        channel.next { _, _ in }
        var replaced: ModuleResultStatus?
        channel.next { status, _ in replaced = status }
        channel.next { _, _ in }
        XCTAssertEqual(replaced, .failure)
        channel.close()
        var closed: ModuleResultStatus?
        channel.next { status, _ in closed = status }
        XCTAssertEqual(closed, .failure)
    }

    func testStatsSummaryUsesNominatedPairAndRelayFlag() {
        let summary = RtcSession.summarize([
            RtcStatSample(id: "o", type: "outbound-rtp", values: ["bytesSent": NSNumber(value: 1_000)]),
            RtcStatSample(id: "i", type: "inbound-rtp", values: ["bytesReceived": NSNumber(value: 500), "packetsLost": NSNumber(value: 2), "jitter": NSNumber(value: 0.01), "kind": "video" as NSString, "framesPerSecond": NSNumber(value: 24)]),
            RtcStatSample(id: "p", type: "candidate-pair", values: ["state": "succeeded" as NSString, "nominated": NSNumber(value: true), "currentRoundTripTime": NSNumber(value: 0.05), "localCandidateId": "l" as NSString]),
            RtcStatSample(id: "l", type: "local-candidate", values: ["candidateType": "relay" as NSString]),
        ])
        XCTAssertEqual(summary["bytesSent"], .integer(1_000))
        XCTAssertEqual(summary["packetsLost"], .integer(2))
        XCTAssertEqual(summary["roundTripTimeMs"], .decimal(50))
        XCTAssertEqual(summary["relayed"], .flag(true))
    }

    func testIceServersParseUrlsAndCredentials() throws {
        let servers = try RtcSession.parseIceServers(#"[{"urls":["turn:t.example:3478"],"username":"u","credential":"p"}]"#)
        XCTAssertEqual(servers.first?.urlStrings, ["turn:t.example:3478"])
        XCTAssertEqual(servers.first?.username, "u")
        XCTAssertThrowsError(try RtcSession.parseIceServers(#"[{"urls":[]}]"#))
    }

    func testCallAudioSwitchesModeRouteTonesAndRestores() {
        XCTAssertTrue(call(audioModule, "start", ["mode": .integer(1)]).ok)
        let session = CallAudioSession.shared
        XCTAssertTrue(session.active)
        XCTAssertEqual(AVAudioSession.sharedInstance().mode, .voiceChat)
        XCTAssertTrue((1...4).contains(session.currentRoute()))
        XCTAssertTrue(call(audioModule, "setSpeaker", ["enabled": .flag(true)]).ok)
        waitUntil(3) { session.currentRoute() == CallAudioSession.routeSpeaker || session.currentRoute() == CallAudioSession.routeBluetooth }
        let route = call(audioModule, "next", [:])
        XCTAssertTrue(route.ok)
        XCTAssertTrue(call(audioModule, "setRingback", ["enabled": .flag(true)]).ok)
        XCTAssertTrue(session.isRingbackPlaying)
        XCTAssertTrue(call(audioModule, "setRingback", ["enabled": .flag(false)]).ok)
        XCTAssertFalse(session.isRingbackPlaying)
        XCTAssertTrue(call(audioModule, "setRingtone", ["enabled": .flag(true)]).ok)
        // An incoming call rings on the loudspeaker, not the receiver.
        XCTAssertTrue(session.ringing)
        XCTAssertEqual(session.currentRoute(), CallAudioSession.routeSpeaker)
        XCTAssertTrue(call(audioModule, "setRingtone", ["enabled": .flag(false)]).ok)
        XCTAssertFalse(session.ringing)
        waitUntil(2) { !session.isRingtonePlaying }
        XCTAssertTrue(call(audioModule, "setMicrophoneMute", ["muted": .flag(true)]).ok)
        XCTAssertTrue(call(audioModule, "stop", [:]).ok)
        XCTAssertFalse(session.active)
        XCTAssertFalse(call(audioModule, "unknown", [:]).ok)
    }

    /// CallKit stops the audio unit without telling WebRTC: its activation has to switch WebRTC's audio off and on.
    private final class Probe: NSObject, RTCAudioSessionDelegate {
        var changes: [Bool] = []
        func audioSession(_ audioSession: RTCAudioSession, didChangeCanPlayOrRecord canPlayOrRecord: Bool) {
            changes.append(canPlayOrRecord)
        }
    }

    func testCallKitActivationRestartsTheAudioAndOwnsTheSession() {
        _ = module
        SystemCallAudio.observe()
        let session = RTCAudioSession.sharedInstance()
        let probe = Probe()
        session.add(probe)
        defer { session.remove(probe) }
        for _ in 0..<2 {
            probe.changes = []
            NotificationCenter.default.post(name: SystemCallAudio.activated, object: AVAudioSession.sharedInstance())
            XCTAssertEqual(Array(probe.changes.suffix(2)), [false, true], "off and then on, in the first call too")
            XCTAssertLessThanOrEqual(probe.changes.count, 3, "one observer per process")
            XCTAssertTrue(session.isActive)
            XCTAssertTrue(SystemCallAudio.ownsSession)
            NotificationCenter.default.post(name: SystemCallAudio.deactivated, object: AVAudioSession.sharedInstance())
            XCTAssertFalse(session.isActive)
            XCTAssertFalse(SystemCallAudio.ownsSession)
            XCTAssertFalse(session.useManualAudio, "audio without CallKit starts by itself again")
        }
    }

    /// Answered call: WebRTC may not open its audio before CallKit activates the session.
    func testAnAnsweredCallWaitsForTheActivation() {
        SystemCallAudio.observe()
        let session = RTCAudioSession.sharedInstance()
        func post(_ name: Notification.Name, _ object: Any) { NotificationCenter.default.post(name: name, object: object) }

        post(SystemCallAudio.answering, NSNumber(value: true))
        XCTAssertTrue(SystemCallAudio.ownsSession)
        XCTAssertTrue(session.useManualAudio)
        XCTAssertFalse(session.isAudioEnabled)
        post(SystemCallAudio.activated, AVAudioSession.sharedInstance())
        XCTAssertTrue(session.isAudioEnabled)

        // Another call is answered over it: the first one goes and the second still waits.
        post(SystemCallAudio.answering, NSNumber(value: true))
        XCTAssertTrue(session.isAudioEnabled)
        post(SystemCallAudio.muted, NSNumber(value: true))
        post(SystemCallAudio.deactivated, AVAudioSession.sharedInstance())
        XCTAssertTrue(SystemCallAudio.mutedBySystem, "muted in the new call, not in the one that goes")
        XCTAssertTrue(SystemCallAudio.ownsSession)
        XCTAssertTrue(session.useManualAudio)
        XCTAssertFalse(session.isAudioEnabled)

        // It ends before the activation: audio without CallKit works again.
        post(SystemCallAudio.answering, NSNumber(value: false))
        XCTAssertFalse(SystemCallAudio.mutedBySystem, "the mute of a call that ended stays with it")
        XCTAssertFalse(SystemCallAudio.ownsSession)
        XCTAssertFalse(session.useManualAudio)
    }

    /// The call ends before CallKit activates its audio: its microphone does not open afterwards.
    func testACallThatEndsBeforeTheActivationNeverOpensItsMicrophone() throws {
        SystemCallAudio.observe()
        func post(_ name: Notification.Name, _ object: Any) { NotificationCenter.default.post(name: name, object: object) }
        func open(_ id: String) throws -> RtcLocalMedia {
            let media = try WebRtcRuntime.createMedia(RtcMediaConfig(id: id, video: false, facing: 1, width: 640, height: 480, fps: 15))
            let started = expectation(description: id)
            media.ensureStarted { _ in started.fulfill() }
            wait(for: [started], timeout: 5)
            return media
        }
        let session = RTCAudioSession.sharedInstance()
        let probe = Probe()
        session.add(probe)
        defer { session.remove(probe) }
        post(SystemCallAudio.answering, NSNumber(value: true))
        let only = try open("ended-1")
        probe.changes = []
        XCTAssertEqual(only.audioTrack?.isEnabled, true)
        post(SystemCallAudio.answering, NSNumber(value: false))
        XCTAssertEqual(only.audioTrack?.isEnabled, false)
        XCTAssertFalse(probe.changes.contains(true), "the audio stays off while the app closes the call")
        WebRtcRuntime.closeMedia("ended-1")
        XCTAssertFalse(session.useManualAudio)

        // The same with another call active when the person answers: its microphone is not a live stream.
        post(SystemCallAudio.answering, NSNumber(value: true))
        post(SystemCallAudio.activated, AVAudioSession.sharedInstance())
        _ = try open("first")
        post(SystemCallAudio.answering, NSNumber(value: true))
        let second = try open("ended-2")
        post(SystemCallAudio.deactivated, AVAudioSession.sharedInstance())
        post(SystemCallAudio.answering, NSNumber(value: false))
        XCTAssertEqual(second.audioTrack?.isEnabled, false)
        XCTAssertTrue(session.useManualAudio)
        _ = try WebRtcRuntime.createMedia(RtcMediaConfig(id: "next", video: false, facing: 1, width: 640, height: 480, fps: 15))
        XCTAssertFalse(session.useManualAudio, "something new opened before the old call closed")
        WebRtcRuntime.closeMedia("next")
        WebRtcRuntime.closeMedia("first")
        WebRtcRuntime.closeMedia("ended-2")

        // A live stream that had its microphone open when the person answered gets it back.
        let live = try open("live")
        post(SystemCallAudio.answering, NSNumber(value: true))
        probe.changes = []
        post(SystemCallAudio.answering, NSNumber(value: false))
        XCTAssertEqual(probe.changes.last, true)
        XCTAssertEqual(live.audioTrack?.isEnabled, true)
        WebRtcRuntime.closeMedia("live")
    }

    /// WebRTC configures the session again when its unit starts: it must use the values of the call.
    func testAnsweringSetsTheCallCategoryAndGivesTheOldOneBack() throws {
        func post(_ name: Notification.Name, _ object: Any) { NotificationCenter.default.post(name: name, object: object) }
        let system = AVAudioSession.sharedInstance()
        SystemCallAudio.observe()
        CallAudioSession.shared.stop()
        try system.setCategory(.ambient, mode: .default)
        defer { try? system.setCategory(.soloAmbient, mode: .default) }

        // Given up before the activation.
        post(SystemCallAudio.answering, NSNumber(value: true))
        XCTAssertEqual(system.category, .playAndRecord)
        XCTAssertEqual(system.mode, .voiceChat)
        post(SystemCallAudio.answering, NSNumber(value: false))
        XCTAssertEqual(system.category, .ambient)
        SystemCallAudio.settle()

        // Activated, and over before the app opened its audio.
        post(SystemCallAudio.answering, NSNumber(value: true))
        post(SystemCallAudio.activated, system)
        XCTAssertEqual(system.category, .playAndRecord)
        post(SystemCallAudio.deactivated, system)
        XCTAssertEqual(system.category, .ambient)
    }

    func testTheCallConfigurationIsTheOneWebRtcUses() throws {
        try? CallAudioSession.shared.start(mode: CallAudioSession.modeVideo)
        XCTAssertEqual(RTCAudioSessionConfiguration.webRTC().mode, AVAudioSession.Mode.videoChat.rawValue)
        XCTAssertTrue(RTCAudioSessionConfiguration.webRTC().categoryOptions.contains(.defaultToSpeaker))
        try? CallAudioSession.shared.setSpeaker(false)
        XCTAssertFalse(RTCAudioSessionConfiguration.webRTC().categoryOptions.contains(.defaultToSpeaker))
        XCTAssertEqual(RTCAudioSessionConfiguration.webRTC().mode, AVAudioSession.Mode.voiceChat.rawValue)
        CallAudioSession.shared.stop()
        XCTAssertEqual(RTCAudioSessionConfiguration.webRTC().mode, AVAudioSession.Mode.voiceChat.rawValue)
    }

    /// The person never sees "muted" while being heard: a track is open only when both buttons allow it.
    func testTheTrackIsOpenOnlyWhenTheAppAndTheSystemScreenAllowIt() throws {
        _ = module
        SystemCallAudio.observe()
        let media = try WebRtcRuntime.createMedia(RtcMediaConfig(id: "mute-test", video: false, facing: 1, width: 640, height: 480, fps: 15))
        defer { WebRtcRuntime.closeMedia("mute-test") }
        func system(_ muted: Bool) { NotificationCenter.default.post(name: SystemCallAudio.muted, object: NSNumber(value: muted)) }
        func app(_ enabled: Bool) {
            SystemCallAudio.appSetMicrophone(enabled, trackOpen: media.audioTrack != nil)
            media.setMicrophone(enabled)
        }
        var asked: [Bool] = []
        let observer = NotificationCenter.default.addObserver(forName: SystemCallAudio.setMuted, object: nil, queue: nil) {
            asked.append(($0.object as? NSNumber)?.boolValue ?? false)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        NotificationCenter.default.post(name: SystemCallAudio.activated, object: AVAudioSession.sharedInstance())

        // Muted on the system screen before the media opens: the setup of the app does not undo it.
        system(true)
        app(true)
        let started = expectation(description: "started")
        media.ensureStarted { _ in started.fulfill() }
        wait(for: [started], timeout: 5)
        XCTAssertEqual(media.audioTrack?.isEnabled, false)
        XCTAssertEqual(asked, [])

        // The person turns it on in the app: it opens and the system screen follows.
        app(true)
        XCTAssertEqual(media.audioTrack?.isEnabled, true)
        XCTAssertEqual(asked, [false])

        // Muted in the app: unmuting on the system screen does not open it.
        app(false)
        system(true)
        system(false)
        XCTAssertEqual(media.audioTrack?.isEnabled, false)

        NotificationCenter.default.post(name: SystemCallAudio.deactivated, object: AVAudioSession.sharedInstance())
    }

    func testRouteMappingPrefersBluetoothThenWired() {
        XCTAssertEqual(CallAudioSession.route(of: [.builtInReceiver]), CallAudioSession.routeEarpiece)
        XCTAssertEqual(CallAudioSession.route(of: [.builtInSpeaker]), CallAudioSession.routeSpeaker)
        XCTAssertEqual(CallAudioSession.route(of: [.headphones]), CallAudioSession.routeWired)
        XCTAssertEqual(CallAudioSession.route(of: [.bluetoothHFP]), CallAudioSession.routeBluetooth)
        XCTAssertTrue(CallAudioSession.categoryOptions(speaker: true, bluetooth: true).contains(.defaultToSpeaker))
        XCTAssertFalse(CallAudioSession.categoryOptions(speaker: false, bluetooth: false).contains(.allowBluetooth))
    }

    private func waitUntil(_ seconds: TimeInterval, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(condition(), "condition not met in \(seconds)s")
    }
}
