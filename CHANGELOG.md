# Changelog

## Unreleased

### Security

- iOS: libwebrtc M155 → M159 (`stasel/WebRTC` 155.0.0 → 159.0.0, still an
  exact pin). The four milestones carry the upstream WebRTC fixes up to
  Chrome 159. The Objective-C headers are the same except for one removed
  constant (`kRTCFieldTrialH264HighProfileKey`) that the plugin does not use,
  so the Swift sources are unchanged. Android stays on `org.jitsi:webrtc`
  155.0.1, the latest build on Maven Central (README, "libwebrtc versions").
- `IceServer::turn()` marks `$credential` as `#[\SensitiveParameter]`: an
  invalid TURN URL no longer puts the credential in the exception trace.

### Docs

- README: new "Privacy" section. Without `relayOnly()`, the ICE candidates
  give the other peer the device's local and public IP addresses. The section
  shows how to relay calls from people who are not contacts, check
  `RtcStats::$relayed`, issue short-lived TURN credentials from the server,
  and declare the app's own iOS camera and microphone strings.

### Changed

- iOS: `UIBackgroundModes` `audio` is the `backgroundAudio` option, off by default
  (push-in/pam-team#741). Every app with the plugin declared it, and App Review rejects apps that
  declare background audio without playing it in the background (guideline 2.5.4).
  `pushinbr/pam-native-calls` declares the mode itself. Requires PAM Native 1.57.0 or later
  (plugin options).

### Upgrading

An app that keeps call audio running in the background without `pam-native-calls` adds the option to
its `pam-native.json`:

```json
{
    "plugins": {
        "webrtc": {
            "backgroundAudio": true
        }
    }
}
```

## 0.4.3 - 2026-12-27

### Fixed

- Android: release builds with R8 no longer crash when a call or a live stream
  starts. libwebrtc 155 loads `org.jni_zero.JniZero` by name in `JNI_OnLoad`;
  R8 removed or renamed it and the process aborted with `JNI DETECTED ERROR IN
  APPLICATION: java_class == null`. The plugin's consumer rules now keep
  that class. Debug builds never showed it. Affects 0.4.0 to 0.4.2.

## 0.4.2 - 2026-12-17

### Fixed

- Android: release builds with R8 compile again. libwebrtc 155 ships
  `Dav1dDecoderJni`, which refers to a class that is not in the library
  (`Dav1dDecoder$Natives`), and R8 stopped with "Missing classes detected".
  Nothing in the library uses it; the plugin's consumer rules now say so.

## 0.4.1 - 2026-12-10

### Fixed

- Android: the camera comes back after another app takes it. Since Android 10
  the top-focused app of a split screen has priority on the camera; when it
  opened the camera, libwebrtc's capturer stopped for good, and the local video
  stayed frozen for the preview and every peer (Google Play's Tier 3,
  T-Multi-Window_Resources). The capture of a `LocalMedia` stream and a
  peer's own capture now start again once the camera is free or the app is
  the top-focused one again. A camera that fails as it opens is retried three
  times in a row, then only when the app gets the top focus back. A camera of
  the app itself (a photo or a code scan during the call) keeps the camera
  while it holds it: a camera that becomes available is reopened only once it
  stayed available for 400 ms, since the camera service reports it available
  for a moment while it hands it to the app's other client.

## 0.4.0 - 2026-12-09

### Security

- libwebrtc M124 → M155 on both platforms: Android `org.jitsi:webrtc` 124.0.0
  → 155.0.1, iOS `stasel/WebRTC` 124.0.0 → 155.0.0. The iOS package is now
  pinned to that exact release, as Android already was: a new resolution no
  longer picks a later 155.x without a plugin release (`pam mobile audit`
  reported the range as `ios.dependency-unpinned`).
  The 31 milestones carry the upstream WebRTC fixes in the RTP/SDP parsers,
  codecs and DTLS, the code a remote peer reaches.

### Changed

- No plugin API changes. The Kotlin sources compile and pass lint unchanged
  against 155.0.1, and every WebRTC Objective-C API the Swift sources use is
  still declared in the M155 framework.
- Android: `libjingle_peerconnection_so.so` grows from 11.4 to 12.6 MB on
  arm64-v8a (7.1 MB on armeabi-v7a). arm64-v8a and x86_64 keep 16 KB-aligned
  segments.
- README: the PAM Native range is `>=1.53.1 <2.0.0`, as the manifest
  requires since 0.3.2.

## 0.3.4 - 2026-11-18

- Fixed: an incoming call rings like the system ringer (speaker, ring volume) and enters communication mode when the ringtone stops.

## 0.3.3 - 2026-11-18

- Tests: the PAM Native range check follows the requirement in composer.json
  (the manifest minimum must equal it, below 2.0.0) instead of a hardcoded
  version. The previous release raised the requirement to 1.53.1 and kept the
  old expectation, so `composer test` failed and blocked the PAM Native
  release certification.

## 0.3.2 - 2026-11-18

- The optional Bluetooth headset permission no longer makes `android.hardware.bluetooth` an implied required feature: the manifest declares it `required="false"`, so Google Play keeps offering apps to devices without Bluetooth.

## 0.3.1 - 2026-11-17

- Android 7.0/7.1 support: the plugin declares minSdk 24 and every newer Android API it uses has a version check and fallback. Requires PAM Native 1.53.1 or later.

## 0.3.0 - 2026-10-06

- Add `LocalMedia`, a shared local stream for group (mesh) calls: one
  microphone track and one camera capturer whose tracks are added to every
  peer configured with `PeerConnection::localMedia()`. Microphone, camera and
  front/back switching act on the single capture, so they apply to all peers;
  peers join (getting the live tracks) and leave without stopping it, and
  closing the stream detaches the remaining peers before releasing the camera.
- `RtcVideoView::preview($media)` (and `<RtcVideoView :media="…">`) renders the
  one local preview of a shared stream.
- Android (`RtcLocalMedia`) and iOS (`RtcLocalMedia.swift`) implementations
  with new `media*` module methods and the optional `localMediaId` on
  `create`; 1:1 sessions are unchanged.
- Android instrumented mesh test (one capturer feeding two connected peers,
  shared toggles and switch, late joiner, leaving peer, stream close), its
  XCTest mirror (uncompiled, needs Mac validation), PHP contract tests and a
  group loopback example.

## 0.2.1 - 2026-10-05

- iOS usage descriptions now match `pam-native-media`/`pam-native-camera`, so
  apps installing these plugins together no longer fail the generated
  Info.plist merge.

## 0.2.0 - 2026-10-05

- iOS: native peer connections on GoogleWebRTC M124 (`stasel/WebRTC` Swift
  package) with offer/answer, trickle ICE, ICE restart, relay-only policy,
  microphone/camera toggles, camera switching, stats and concurrent sessions;
  the same push-style event channel as Android.
- iOS: `RtcVideoView` renders local/remote tracks with `RTCMTLVideoView`
  (cover/contain, mirroring) and rebinds when tracks change.
- iOS: `CallAudio` on `AVAudioSession` with route events, speaker/Bluetooth/
  wired routing, proximity monitoring, ringback, ringtone with vibration and
  microphone mute; the plugin declares the `audio` background mode.
- XCTest mirror of the Android instrumented suite (`ios/Tests`). The iOS code
  was parse-checked only (no Xcode on the release machine) and needs device
  validation.

## 0.1.0 - 2026-10-05

- Add `PeerConnection` with STUN/TURN servers, lazy native sessions, offer/answer,
  trickle ICE, ICE restart, relay-only policy, microphone and camera toggles,
  camera switching, stats and multiple concurrent sessions.
- Deliver `RtcEventKind` events (ICE candidate, connection state, remote track,
  renegotiation needed, local ready, failure) through a push-style module event
  channel instead of polling.
- Add the `RtcVideoView` component and `<RtcVideoView>` template tag, rendered
  natively from a shared EGL context into a `TextureView` with cover/contain fit
  and mirroring; renderers rebind automatically when tracks change.
- Add `CallAudio` (replacement for InCallManager): communication focus and mode,
  speaker/earpiece/wired/Bluetooth routing with route events, ringback, ringtone
  with vibration, microphone mute and proximity wake lock.
- Android instrumented loopback-call suite and PHP contract tests.
