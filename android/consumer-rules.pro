-keep class org.webrtc.** { *; }
-keep class dev.pam.webrtc.WebRtcModule { <init>(android.content.Context); }
-keep class dev.pam.webrtc.CallAudioModule { <init>(android.content.Context); }
-keep class dev.pam.webrtc.RtcVideoViewFactory { <init>(android.content.Context); }
# libwebrtc ships Dav1dDecoderJni (AV1 software decoder) without the class it
# points to. Nothing in the library reaches it; R8 only has to be told.
-dontwarn org.webrtc.Dav1dDecoder$Natives
