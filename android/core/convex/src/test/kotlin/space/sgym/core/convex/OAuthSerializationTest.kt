package space.sgym.core.convex

import org.junit.Assert.assertEquals
import org.junit.Test

class OAuthSerializationTest {

    @Test
    fun oAuthStartHoldsRedirectAndVerifier() {
        val start = OAuthStart(
            redirect = "https://appleid.apple.com/auth/authorize?client_id=com.oleksandrkre.sgym",
            verifier = "pkce-verifier-12345",
        )
        assertEquals("https://appleid.apple.com/auth/authorize?client_id=com.oleksandrkre.sgym", start.redirect)
        assertEquals("pkce-verifier-12345", start.verifier)
    }

    @Test
    fun oAuthSignInHidesCodeInToString() {
        val signIn = OAuthSignIn(
            provider = "apple",
            code = "secret-auth-code-999",
            verifier = "pkce-verifier-12345",
        )
        assertEquals("OAuthSignIn(provider=apple, code=…)", signIn.toString())
        assertEquals("apple", signIn.provider)
        assertEquals("secret-auth-code-999", signIn.code)
        assertEquals("pkce-verifier-12345", signIn.verifier)
    }
}
