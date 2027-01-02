<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/banner-dark.svg">
  <img src=".github/assets/banner-light.svg" width="880" alt="pam-native-webrtc: Voice and video calls from PHP: native peer connections, GPU video and call audio routing.">
</picture>

**Voice and video calls from PHP, with every frame staying native.**<br>
Native WebRTC peer connections, GPU video rendering and call audio routing for PAM Native applications.

[![Packagist](https://img.shields.io/packagist/v/pushinbr/pam-native-webrtc?label=packagist&color=f53003)](https://packagist.org/packages/pushinbr/pam-native-webrtc)
![PHP 8.5](https://img.shields.io/badge/php-8.5-777bb4)
[![License](https://img.shields.io/github/license/push-in/pam-native-webrtc?color=1f6feb)](LICENSE)

[Install](#install) · [Quick example](#quick-example) · [Platforms](#platform-support) · [Permissions](#requirements) · [Privacy](#privacy) · [Guide](docs/guide.md) · [Issues](https://github.com/push-in/pam-native-webrtc/issues)

</div>

<a id="install"></a>
## <picture><img src=".github/assets/icons/terminal.svg" width="22" height="22" alt=""></picture> Install

Inside a PAM Native project, add only this capability:

```sh
pam composer require pushinbr/pam-native-webrtc
pam doctor --fix
```

The package is a PAM Native plugin discovered from Composer; nothing is added to `pam-native.json`. It requires `pushinbr/pam-native` `>=1.0.35 <2.0.0` and PHP 8.5. The PHP provider registers the `<RtcVideoView>` template tag.

New to PAM? Create a project with `pam init my-app --template native` (see the [PAM Native overview](https://pamphp.com/native/overview/)).

<a id="quick-example"></a>
## <picture><img src=".github/assets/icons/code.svg" width="22" height="22" alt=""></picture> Quick example

```php
use Pam\Native\WebRtc\{IceCandidate, IceServer, PeerConnection, SessionDescription};

$pc = PeerConnection::create([IceServer::stun('stun:stun.l.google.com:19302')])
    ->video()
    ->onIceCandidate(fn (IceCandidate $c) => $signaling->send('ice', $c->toArray()));

$pc->startLocal(function (bool $ok, string $error) use ($pc, $signaling): void {
    $pc->offer(fn (?SessionDescription $offer) => $signaling->send('offer', $offer?->toArray()));
});
```

PHP drives the call (signalling, state, UI); the platform WebRTC stack moves the media. Session descriptions and ICE candidates cross the bridge as small typed values, events are pushed through one pending module completion per session (no polling, no timers), and video frames are drawn natively into the view tree without ever reaching PHP.

The full walk-through (peer connection, group calls with `LocalMedia`, `RtcVideoView`, `CallAudio`, the event contract, a real app example) and the API reference are in [docs/guide.md](docs/guide.md).

<a id="platform-support"></a>
## <picture><img src=".github/assets/icons/grid.svg" width="22" height="22" alt=""></picture> Platform support

| Platform | Support | Notes |
| --- | --- | --- |
| Android | API 24+ | WebRTC M155 (`org.jitsi:webrtc` 155.0.1, the latest build published on Maven Central); see [libwebrtc versions](#libwebrtc-versions) |
| iOS | 15.0+ | WebRTC M159 (`stasel/WebRTC` 159.0.0 Swift package); not validated on a device yet |
| PAM Native | 1.57.0 to < 2.0.0 | From `pam-native.plugin.json` (plugin options); PHP 8.5+ |

<a id="libwebrtc-versions"></a>
**libwebrtc versions.** Both platforms pin an exact prebuilt libwebrtc, so a dependency resolution never changes the code that parses what the remote peer sends; a new milestone ships only with a plugin release. iOS uses the latest `stasel/WebRTC` release (M159). On Android, `org.jitsi:webrtc` 155.0.1 is the latest build on Maven Central, so Android stays on M155 until a newer build is published. Of the WebRTC fixes in Chrome 158 and 159, the one in libwebrtc itself (chromium bug 574066210, a stale receive frame transformer delegate) is reached only through encoded frame transforms (insertable streams), which this plugin does not expose.

<a id="requirements"></a>
## <picture><img src=".github/assets/icons/shield.svg" width="22" height="22" alt=""></picture> Permissions and requirements

| Platform | Declared by the plugin |
| --- | --- |
| Android | `INTERNET`, `ACCESS_NETWORK_STATE`, `CAMERA`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `WAKE_LOCK`, `VIBRATE`, and `BLUETOOTH` (`maxSdkVersion="30"`, for SCO routing on Android 11 and older). Camera and microphone are optional features (`android:required="false"`). |
| iOS | `NSCameraUsageDescription` ("Capture photos and videos."), `NSMicrophoneUsageDescription` ("Record audio with videos."), Frameworks `AVFoundation`, `AudioToolbox`. `UIBackgroundModes` `audio` only with the `backgroundAudio` option (see below). |

**Background audio (option).** A call whose audio must continue while the app is in the background needs `UIBackgroundModes` `audio`. App Review rejects apps that declare it without playing audio in the background (guideline 2.5.4), for example an app that only watches a stream or calls in the foreground. So the mode is off unless the app turns it on in `pam-native.json`:

```json
{
    "plugins": {
        "webrtc": {
            "backgroundAudio": true
        }
    }
}
```

`pushinbr/pam-native-calls` declares the audio mode itself (together with `voip`), so CallKit apps need no option. On Android, `BLUETOOTH` stays: it is a normal permission without a prompt, and SCO routing to a headset needs it on Android 11 and older, also in the foreground.

Request `PermissionKind::Microphone` (and `PermissionKind::Camera` for video) with the core `Permissions` API **before** `startLocal()`.

- Android dependency `org.jitsi:webrtc:155.0.1` adds `libjingle_peerconnection_so.so` for each ABI: 12.6 MB on arm64-v8a, 7.1 MB on armeabi-v7a, 16.6 MB on x86_64 and 13.0 MB on x86 (uncompressed). The 64-bit libraries have 16 KB-aligned segments.
- The iOS camera and microphone strings are identical to `pam-native-media`/`pam-native-camera` on purpose: the CLI fails the Info.plist merge when two plugins declare different values for the same key.
- For incoming calls on iOS use `pushinbr/pam-native-calls` (CallKit). Apps cannot play the user's system ringtone; `CallAudio::ringtone()` plays an alert sound with vibration instead. With CallKit, start `CallAudio` after CallKit activates the audio session (`Notification.Name.pamCallAudioActivated`).

<a id="privacy"></a>
## <picture><img src=".github/assets/icons/shield.svg" width="22" height="22" alt=""></picture> Privacy: what the other peer learns

By default the session gathers `host` and server-reflexive (`srflx`) ICE candidates on both platforms (`android/src/main/kotlin/dev/pam/webrtc/RtcSession.kt`, `ios/Sources/RtcSession.swift`). Unlike a browser, the native WebRTC stack does not hide local addresses behind mDNS names, so the candidates your `onIceCandidate` handler sends through signalling give the other peer **the device's local network address and its public IP address** (approximate location, carrier). This already happens when the app only receives an offer and answers it.

When people who do not know each other can call (marketplace, support, social apps), keep these addresses away from the other peer:

- **Relay calls from people who are not contacts.** `relayOnly()` makes the session gather TURN relay candidates only, so the peer sees the TURN server's address instead of the device's. Each side hides only its own addresses: the callee configures its own session. `relayOnly()` is a configuration method, so decide before the first `startLocal()`, `offer()` or `answer()`.
- **Do not answer before the user accepts.** Candidates are gathered once the session has a local description (`offer()` or `answer()`); ring first, and call `answer()` only after the user picks up.
- **Check it in the field:** `RtcStats::$relayed` is `true` when the selected candidate pair goes through a TURN relay.

```php
use Pam\Native\WebRtc\{IceCandidate, IceServer, PeerConnection, RtcStats};

// $turn: short-lived credentials your backend issued for this user (see below).
$pc = PeerConnection::create([IceServer::turn($turn['urls'], $turn['username'], $turn['credential'])])
    ->relayOnly(!$callerIsContact)
    ->onIceCandidate(fn (IceCandidate $c) => $signaling->send('ice', $c->toArray()));

// Once connected:
$pc->stats(function (?RtcStats $stats) use ($log): void {
    if ($stats !== null && !$stats->relayed) {
        $log->warning('Call is not relayed.');
    }
});
```

**TURN credentials:** issue them on your server, per user and with a short lifetime (the TURN REST API scheme: an HMAC of an expiry timestamp and the user id, which coturn checks with `use-auth-secret`), and fetch them before each call. Never ship a fixed TURN username and password in the app: they reach the app process, and anyone with the app can read them and use your relay. `IceServer::turn()` marks the credential as `#[\SensitiveParameter]`, so it does not appear in exception traces.

**iOS permission prompts:** the camera and microphone strings declared by this plugin are generic on purpose (shared with `pam-native-media` and `pam-native-camera`). A calling app should declare its own `NSCameraUsageDescription` and `NSMicrophoneUsageDescription` in `ios.usageDescriptions` of `pam-native.json`, saying what the call uses them for (App Store Review Guideline 5.1.1). The app's values take precedence over the plugin's.

<a id="what-you-can-build"></a>
## <picture><img src=".github/assets/icons/sparkle.svg" width="22" height="22" alt=""></picture> What you can build

- **Peer connections**: offer/answer, trickle ICE, STUN/TURN, ICE restart, relay-only policy, microphone and camera toggles, camera switching, stats and any number of concurrent sessions.
- **Group calls**: `LocalMedia` opens one microphone and one camera and adds the same tracks to every peer of a mesh; mute, camera and front/back switch apply to all peers, peers join and leave freely and one preview renders it.
- **Native video**: `RtcVideoView` renders local and remote tracks (EGL `TextureView` on Android, Metal `RTCMTLVideoView` on iOS), composes with declarative overlays and rebinds by itself when tracks change.
- **Call audio**: `CallAudio` replaces `react-native-incall-manager`: communication audio focus and mode, speaker/earpiece, wired and Bluetooth routing with route events, ringback, ringtone with vibration, microphone mute and the proximity screen-off.

| | |
| --- | --- |
| **Best for** | 1:1 and small-group (mesh) voice and video calls, support video chat, telemedicine, walkie-talkie |
| **Application model** | Composer package + generated native integration (`webrtc` and `call-audio` modules, `webrtc.video` view) |
| **Design rule** | Media and audio routing only; signalling, TURN credentials and the call UI belong to your app |

<a id="troubleshooting"></a>
## <picture><img src=".github/assets/icons/bug.svg" width="22" height="22" alt=""></picture> Limits and troubleshooting

- **`startLocal()` fails with a camera error:** the camera permission was not granted, or another app holds the camera.
- **Local video froze while another app used the camera (Android):** since 0.4.1 the capture starts again by itself once the camera is free or the app is the top-focused one again in split screen; 0.4.0 and older need `enableCamera(false)` then `enableCamera(true)`.
- **No audio on Bluetooth (Android 12+):** routing uses `setCommunicationDevice`; the headset must be connected and support calls (SCO/LE). Call `bluetooth(false)` to force built-in outputs.
- **Connection stays `Connecting` on mobile networks:** add a TURN server; test with `relayOnly()` and check `RtcStats::$relayed`. `relayOnly()` also keeps the device's IP addresses away from the peer ([Privacy](#privacy)).
- **Video view is black:** render `RtcVideoView` with an explicit size (or absolute fill); the session id must match the `PeerConnection` id.
- **Two plugins conflict on iOS camera strings:** keep this package's strings or align the other plugin; the generated Info.plist rejects conflicting values.
- **Second peer of a group call fails with a camera error:** each peer opened its own capture; configure them with `localMedia($media)`.
- **iOS validation:** the iOS implementation was parse-checked and mirrors the Android suite (`ios/Tests/WebRtcTests.swift`) but has not been validated on a device yet.

<a id="compatibility"></a>
## <picture><img src=".github/assets/icons/layers.svg" width="22" height="22" alt=""></picture> Compatibility

| `pushinbr/pam-native-webrtc` | `pushinbr/pam-native` | Android | iOS |
| --- | --- | --- | --- |
| 0.5.0 | `>=1.57.0 <2.0.0` (tested with 1.57.0) | API 24+, WebRTC M155 | 15+, WebRTC M159 |
| 0.4.0 | `>=1.53.1 <2.0.0` (tested with 1.55.0) | API 24+, WebRTC M155 | 15+, WebRTC M155 |
| 0.3.0 | `>=1.0.35 <2.0.0` (tested with 1.14.x) | API 26+, WebRTC M124 | 15+, GoogleWebRTC M124 |
| 0.2.1 | `>=1.0.35 <2.0.0` (tested with 1.14.x) | API 26+, WebRTC M124 | 15+, GoogleWebRTC M124 |
| 0.2.0 | `>=1.0.35 <2.0.0` | API 26+ | 15+ (Info.plist strings conflict with `pam-native-media`) |
| 0.1.x | `>=1.0.35 <2.0.0` | API 26+ | Not supported |

Tests: `pam tests/run.php` runs the PHP contracts; the instrumented Android suite runs a real loopback call. Details in [docs/guide.md#tests](docs/guide.md#tests).

<a id="docs"></a>
## <picture><img src=".github/assets/icons/book.svg" width="22" height="22" alt=""></picture> Docs

- [Guide and API reference](docs/guide.md)
- [Peer connection](docs/guide.md#peer-connection)
- [Group calls](docs/guide.md#group-calls-shared-local-media)
- [Call audio](docs/guide.md#call-audio)
- [Example app](example/)
- [PAM Native overview](https://pamphp.com/native/overview/)
- [Changelog](CHANGELOG.md)
- [Report an issue](https://github.com/push-in/pam-native-webrtc/issues)

<a id="pam-ecosystem"></a>
## <picture><img src=".github/assets/icons/plug.svg" width="22" height="22" alt=""></picture> Part of the PAM ecosystem

<p align="center"><picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/pam-wordmark-dark.svg">
  <img src=".github/assets/pam-wordmark-light.svg" height="56" alt="PAM">
</picture></p>

PAM runs PHP natively on servers, desktops and phones. This repository is one piece of it.

| [**PAM**](https://github.com/push-in/pam) | [**PAM Desktop**](https://github.com/push-in/pam-desktop) | [**PAM Native**](https://github.com/push-in/pam-native) | [**Ecosystem**](https://github.com/push-in/pam#ecosystem) |
| --- | --- | --- | --- |
| the runtime and CLI | native desktop apps in PHP | native Android and iOS apps in PHP | every official package and plugin |

<sub>Docs: [pamphp.com](https://pamphp.com/introduction/) · [Issues](https://github.com/push-in/pam-native-webrtc/issues)</sub>

<p align="center"><sub><a href="LICENSE">Apache License 2.0</a> · Made in Brazil by Pushin</sub></p>
