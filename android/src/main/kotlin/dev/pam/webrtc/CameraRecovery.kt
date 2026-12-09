package dev.pam.webrtc

import android.content.Context
import android.hardware.camera2.CameraManager
import android.os.Handler
import android.os.Looper
import org.webrtc.CameraVideoCapturer

/**
 * Gets the camera back after the system took it away from a capture.
 *
 * The camera service disconnects a capture when another client opens the
 * camera: since Android 10 the top-focused app of a split screen has priority
 * on it. libwebrtc's CameraCapturer then stops for good (it calls
 * `stopCapture()` on a disconnect and on an error). Google Play's Tier 3
 * (T-Multi-Window_Resources) wants the app to regain the camera once it is the
 * top-focused app again, as CameraX does: this handler waits for the camera to
 * become available, or for the camera access priorities to change (the app
 * got the top focus back), and asks its owner to start the capture again.
 *
 * A camera that becomes available is reopened only after [REOPEN_DELAY_MS],
 * and only if it is still available then. The camera service may report it
 * available for a moment while it hands it to another client of this same
 * app (pam-native-camera, pam-native-scanner): that client has the capture's
 * priority, and reopening at once would take the camera from it.
 *
 * It listens only while a capture is lost: the first frame of the restarted
 * capture and the owner turning the camera off stop it; [close] ends it.
 */
internal class CameraRecovery(
    context: Context,
    /** The capture stopped on its own. Called on libwebrtc's camera thread. */
    private val onLost: () -> Unit,
    /** The camera may be usable again: start the capture if it is still wanted. Called on the main thread. */
    private val onRetry: () -> Unit,
) : CameraVideoCapturer.CameraEventsHandler {
    private val manager = context.getSystemService(CameraManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private val lock = Any()
    private val policy = CameraRetryPolicy()
    private var camera: String? = null
    private var closed = false

    /** On the main thread: the lost camera stayed available for [REOPEN_DELAY_MS]. */
    private val reopen = Runnable {
        if (synchronized(lock) { !closed && policy.cameraAvailable() }) onRetry()
    }

    private val availability = object : CameraManager.AvailabilityCallback() {
        override fun onCameraAvailable(cameraId: String) {
            if (synchronized(lock) { !closed && cameraId == camera }) {
                main.removeCallbacks(reopen)
                main.postDelayed(reopen, REOPEN_DELAY_MS)
            }
        }

        // Another client opened it within the delay: the release was not real.
        override fun onCameraUnavailable(cameraId: String) {
            if (synchronized(lock) { cameraId == camera }) main.removeCallbacks(reopen)
        }

        // API 29+: the app became (or stopped being) the top-focused one.
        override fun onCameraAccessPrioritiesChanged() {
            if (synchronized(lock) { !closed && policy.prioritiesChanged() }) onRetry()
        }
    }

    override fun onCameraOpening(cameraName: String?) {
        synchronized(lock) { camera = cameraName }
    }

    override fun onFirstFrameAvailable() = stop()

    override fun onCameraDisconnected() = lost()

    override fun onCameraError(errorDescription: String?) = lost()

    override fun onCameraFreezed(errorDescription: String?) = Unit

    override fun onCameraClosed() = Unit

    /** Stops waiting for the camera: a frame arrived, or the owner turned the camera off. */
    fun stop() {
        main.removeCallbacks(reopen)
        if (synchronized(lock) { policy.settled() }) manager.unregisterAvailabilityCallback(availability)
    }

    /** The owner closed for good: stops waiting, and a loss reported later does nothing. */
    fun close() {
        synchronized(lock) { closed = true }
        stop()
    }

    private fun lost() {
        if (synchronized(lock) { closed }) return
        onLost()
        // Registering reports the cameras that are available right now.
        if (synchronized(lock) { !closed && policy.lost() }) manager.registerAvailabilityCallback(availability, main)
    }

    internal companion object {
        /** How long a lost camera must stay available before the capture reopens it. */
        const val REOPEN_DELAY_MS = 400L
    }
}

/**
 * When a lost capture tries the camera again. A camera that becomes available
 * is retried at once, but only [maxAvailabilityRetries] times in a row without
 * a frame: a camera that fails after it opens becomes available again as it
 * closes, and would otherwise be reopened in a loop. A change of the camera
 * access priorities (the app got the top focus) always retries.
 */
internal class CameraRetryPolicy(private val maxAvailabilityRetries: Int = 3) {
    private var listening = false
    private var retryPending = false
    private var failedRetries = 0

    /** The capture stopped on its own; true when the caller must start listening. */
    fun lost(): Boolean {
        if (retryPending) {
            retryPending = false
            failedRetries++
        }
        if (listening) return false
        listening = true
        return true
    }

    /** The lost camera became available; true when the caller must retry. */
    fun cameraAvailable(): Boolean = retryIf(listening && failedRetries < maxAvailabilityRetries)

    /** The camera access priorities changed; true when the caller must retry. */
    fun prioritiesChanged(): Boolean = retryIf(listening)

    /** A frame arrived, or the owner stopped the capture; true when the caller must stop listening. */
    fun settled(): Boolean {
        retryPending = false
        failedRetries = 0
        val wasListening = listening
        listening = false
        return wasListening
    }

    private fun retryIf(allowed: Boolean): Boolean {
        if (allowed) retryPending = true
        return allowed
    }
}
