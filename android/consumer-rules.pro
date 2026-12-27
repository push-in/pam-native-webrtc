-keep class org.webrtc.** { *; }
# libwebrtc loads org.jni_zero.JniZero by name in JNI_OnLoad and calls init().
# Without it the process aborts ("java_class == null") as soon as WebRTC starts.
# Only init(): the rest of the package points to classes the library does not ship.
-keep class org.jni_zero.JniZero { java.lang.Object[] init(boolean); }
-keep class dev.pam.webrtc.WebRtcModule { <init>(android.content.Context); }
-keep class dev.pam.webrtc.CallAudioModule { <init>(android.content.Context); }
-keep class dev.pam.webrtc.RtcVideoViewFactory { <init>(android.content.Context); }
# libwebrtc ships Dav1dDecoderJni (AV1 software decoder) without the class it
# points to. Nothing in the library reaches it; R8 only has to be told.
-dontwarn org.webrtc.Dav1dDecoder$Natives
