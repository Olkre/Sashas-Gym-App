package space.sgym.android

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AppLinkTest {
    @Test
    fun resolvesNativeAndWebLinks() {
        assertEquals(AppLink.Home, AppLink.parse("https://sgym.fyi/app"))
        assertEquals(AppLink.Coach, AppLink.parse("https://www.sgym.fyi/app/chat?from=home"))
        assertEquals(AppLink.Workout, AppLink.parse("fastgym://workout"))
        assertEquals(AppLink.Workout, AppLink.parse("https://sgym.fyi/app/session-active"))
        assertEquals(AppLink.Exercise("Bench Press + Pause"), AppLink.parse("sgymapp://exercises/Bench%20Press%20+%20Pause"))
        assertEquals(AppLink.Session("abc"), AppLink.parse("fastgym://session/abc"))
        assertEquals(AppLink.Plans, AppLink.parse("https://sgym.fyi/app/planned-workouts/abc"))
        assertEquals(AppLink.Member("abc"), AppLink.parse("https://sgym.fyi/app/athletes/abc"))
        assertEquals(AppLink.Policies, AppLink.parse("sgymapp:///privacy"))
    }

    @Test
    fun rejectsUntrustedOriginsAndLeavesOauthToAuth() {
        assertNull(AppLink.parse("https://sgym.fyi.example.org/app/coach"))
        assertNull(AppLink.parse("https://sgym.fyi@other.example/app/coach"))
        assertNull(AppLink.parse("http://sgym.fyi/app/coach"))
        assertNull(AppLink.parse("sgymapp://auth?code=abc"))
        assertNull(AppLink.parse("fastgym:workout"))
    }

    @Test
    fun invalidRouteArgumentsFallBackWithoutBeingPassedToFeatures() {
        assertEquals(AppLink.Exercises, AppLink.parse("fastgym://exercises/a%2Fb"))
        assertEquals(AppLink.Home, AppLink.parse("https://sgym.fyi/app/users/%2E%2E"))
        assertEquals(AppLink.Home, AppLink.parse("https://sgym.fyi/app/sessions/%00"))
        assertNull(AppLink.parse("fastgym://exercises/%Q"))
    }
}
