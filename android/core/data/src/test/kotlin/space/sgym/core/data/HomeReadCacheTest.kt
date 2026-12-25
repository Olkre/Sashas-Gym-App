package space.sgym.core.data

import java.util.Base64
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test

class HomeReadCacheTest {
    @Test
    fun localReadsFollowTheAccountAcrossSessionRotation() {
        val initial = accountFromToken(token("athlete|session-one"))
        val renewed = accountFromToken(token("athlete|session-two"))
        assertEquals("athlete", initial)
        assertEquals(initial, renewed)
        assertNull(accountFromToken("invalid token"))
        assertNull(accountFromToken(token("|missing-account")))
    }

    @Test
    fun accountsAndDeploymentsUseDifferentCacheDirectories() {
        val namespace = homeCacheNamespace("https://production.example", "athlete")
        assertNotEquals(namespace, homeCacheNamespace("https://production.example", "guest"))
        assertNotEquals(namespace, homeCacheNamespace("https://test.example", "athlete"))
    }

    private fun token(subject: String): String {
        val payload = Base64.getUrlEncoder().withoutPadding().encodeToString("""{"sub":"$subject"}""".encodeToByteArray())
        return "header.$payload.signature"
    }
}
