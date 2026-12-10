package dev.pam.webrtc

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.atomic.AtomicInteger
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class CameraRecoveryTest {
    /** A loss that libwebrtc reports after the owner closed (its camera thread lags) starts nothing. */
    @Test
    fun aClosedRecoveryIgnoresALaterLoss() {
        val losses = AtomicInteger()
        val retries = AtomicInteger()
        val recovery = CameraRecovery(
            InstrumentationRegistry.getInstrumentation().targetContext,
            onLost = { losses.incrementAndGet() },
            onRetry = { retries.incrementAndGet() },
        )
        recovery.close()
        recovery.onCameraDisconnected()
        recovery.onCameraError("camera 1 was disconnected")
        // Any reopen would come after the delay; nothing may be waiting either.
        Thread.sleep(CameraRecovery.REOPEN_DELAY_MS + 200)
        InstrumentationRegistry.getInstrumentation().waitForIdleSync()
        assertEquals(0, losses.get())
        assertEquals(0, retries.get())
    }
}
