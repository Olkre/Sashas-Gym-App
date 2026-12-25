package space.sgym.core.convex

import org.junit.Assert.assertEquals
import org.junit.Test

class FriendlyAuthErrorTest {
    @Test
    fun wrongPasswordIsReadable() {
        assertEquals(
            "Wrong password. Try again.",
            friendlyAuthError("[Request ID: x] Server Error\nUncaught Error: InvalidSecret", SIGN_IN_FAILED),
        )
    }

    @Test
    fun redactedProductionErrorUsesCallFallback() {
        assertEquals(SIGN_IN_FAILED, friendlyAuthError("[Request ID: 32c1] Server Error", SIGN_IN_FAILED))
    }
}
