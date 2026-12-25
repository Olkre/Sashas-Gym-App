package space.sgym.core.convex

import java.io.IOException
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class AuthRefreshResponseTest {
    @Test
    fun acceptsANewSession() {
        val response = Json.parseToJsonElement("""{"tokens":{"token":"jwt","refreshToken":"next"}}""")
        assertEquals(AuthSession("jwt", "next"), decodeRenewedSession(Json, response))
    }

    @Test
    fun distinguishesARefusalFromAnIncompleteResponse() {
        assertThrows(AuthRejectedException::class.java) {
            decodeRenewedSession(Json, Json.parseToJsonElement("""{"tokens":null}"""))
        }
        for (body in listOf("{}", """{"tokens":{"token":"jwt"}}""")) {
            assertThrows(IOException::class.java) {
                decodeRenewedSession(Json, Json.parseToJsonElement(body))
            }
        }
    }
}
