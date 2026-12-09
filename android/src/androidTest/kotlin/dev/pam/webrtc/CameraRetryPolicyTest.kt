package dev.pam.webrtc

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class CameraRetryPolicyTest {
    @Test
    fun nothingIsRetriedWhileTheCaptureRuns() {
        val policy = CameraRetryPolicy()
        assertFalse(policy.cameraAvailable())
        assertFalse(policy.prioritiesChanged())
        assertFalse("nothing to stop", policy.settled())
    }

    @Test
    fun aLostCaptureListensOnceAndRetriesWhenTheCameraIsFree() {
        val policy = CameraRetryPolicy()
        assertTrue("the first loss starts listening", policy.lost())
        assertFalse("a second report of the same loss does not register again", policy.lost())
        assertTrue(policy.cameraAvailable())
        assertTrue("the first frame stops listening", policy.settled())
        assertFalse(policy.cameraAvailable())
    }

    @Test
    fun availabilityRetriesStopAfterThreeFailuresInARowButAFocusChangeStillRetries() {
        val policy = CameraRetryPolicy()
        policy.lost()
        repeat(3) {
            assertTrue("retry ${it + 1}", policy.cameraAvailable())
            assertFalse(policy.lost())
        }
        assertFalse("a camera that fails as it opens is not reopened in a loop", policy.cameraAvailable())
        assertTrue("getting the top focus back retries", policy.prioritiesChanged())
        assertFalse(policy.lost())
        assertFalse(policy.cameraAvailable())
    }

    @Test
    fun aFrameOrTheOwnerStoppingResetsTheFailures() {
        val policy = CameraRetryPolicy()
        policy.lost()
        repeat(3) {
            policy.cameraAvailable()
            policy.lost()
        }
        assertFalse(policy.cameraAvailable())
        assertTrue(policy.settled())
        assertTrue(policy.lost())
        assertTrue("a capture that ran again starts over", policy.cameraAvailable())
    }

    /** A recovery that worked leaves no retry pending: the next loss has all three retries. */
    @Test
    fun aRecoveryThatWorkedLeavesTheNextLossAllItsRetries() {
        val policy = CameraRetryPolicy()
        assertTrue(policy.lost())
        assertTrue(policy.cameraAvailable())
        assertTrue("the first frame of the restarted capture", policy.settled())
        assertTrue(policy.lost())
        repeat(3) {
            assertTrue("retry ${it + 1} after the next loss", policy.cameraAvailable())
            assertFalse(policy.lost())
        }
        assertFalse(policy.cameraAvailable())
    }

    @Test
    fun aLossWithoutARetryDoesNotCountAsAFailure() {
        val policy = CameraRetryPolicy()
        policy.lost()
        policy.lost()
        policy.lost()
        repeat(3) {
            assertTrue("retry ${it + 1}", policy.cameraAvailable())
            policy.lost()
        }
        assertFalse(policy.cameraAvailable())
    }
}
