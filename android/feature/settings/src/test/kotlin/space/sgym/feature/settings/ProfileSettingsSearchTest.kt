package space.sgym.feature.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import space.sgym.feature.settings.ProfileSettingRow.Anatomy
import space.sgym.feature.settings.ProfileSettingRow.BodyWeight
import space.sgym.feature.settings.ProfileSettingRow.Delete
import space.sgym.feature.settings.ProfileSettingRow.DisplayName
import space.sgym.feature.settings.ProfileSettingRow.ExportData
import space.sgym.feature.settings.ProfileSettingRow.ImportData
import space.sgym.feature.settings.ProfileSettingRow.Language
import space.sgym.feature.settings.ProfileSettingRow.Privacy
import space.sgym.feature.settings.ProfileSettingRow.RestReminder
import space.sgym.feature.settings.ProfileSettingRow.SignOut
import space.sgym.feature.settings.ProfileSettingRow.TrainingSetup
import space.sgym.feature.settings.ProfileSettingRow.WeightUnit

class ProfileSettingsSearchTest {
    private val candidates: List<Pair<ProfileSettingRow, String?>> = listOf(
        Privacy to "Profile",
        BodyWeight to "Profile",
        Language to "Preferences",
        WeightUnit to "Preferences",
        Anatomy to "Preferences",
        TrainingSetup to "Training",
        RestReminder to "Notifications",
        ImportData to "Your data",
        ExportData to "Your data",
        SignOut to "Account",
        Delete to "Danger zone",
        DisplayName to null,
    )

    private fun rank(query: String) = ProfileSettingsSearch.rank(candidates, query)

    @Test
    fun bodyWeightSurvivesTyposAndRunTogetherSpellings() {
        for (query in listOf("body weight", "Bosy weight", "bodywieght", "bodyweight", "BODY  WEIGHT")) {
            assertEquals(query, BodyWeight, rank(query).first())
        }
        assertTrue(BodyWeight in rank("wieght").take(3))
        assertTrue(BodyWeight in rank("weigh in"))
        assertTrue(BodyWeight in rank("weigh-in"))
        assertTrue(rank("bmi").containsAll(listOf(BodyWeight, WeightUnit)))
        assertTrue(rank("body weight").containsAll(listOf(BodyWeight, WeightUnit, TrainingSetup)))
        assertTrue(BodyWeight in rank("profile"))
    }

    @Test
    fun otherSettingsTolerateTypos() {
        assertEquals(Language, rank("lanugage").first())
        assertEquals(Language, rank("langauge").first())
        assertEquals(ExportData, rank("exprot").first())
        assertEquals(RestReminder, rank("notifcations").first())
        assertEquals(Privacy, rank("privcy").first())
        assertEquals(Delete, rank("delte account").first())
        assertEquals(SignOut, rank("sing out").first())
    }

    @Test
    fun matchClassesRankExactPrefixSubstringFuzzyThenSubsequence() {
        val score = ProfileSettingsSearch::tokenMatchScore
        val exact = score("weight", "weight")
        val prefix = score("weig", "weight")
        val substring = score("eigh", "weight")
        val fuzzy = score("wieght", "weight")
        val subsequence = score("wgt", "weight")
        assertTrue(exact > prefix)
        assertTrue(prefix > substring)
        assertTrue(substring > fuzzy)
        assertTrue(fuzzy > subsequence)
        assertTrue(subsequence > 0)
    }

    @Test
    fun editBudgetIsOneUpToFourLettersAndTwoBeyond() {
        assertTrue(ProfileSettingsSearch.tokenMatchScore("bosy", "body") > 0)
        assertEquals(0, ProfileSettingsSearch.tokenMatchScore("bsxy", "body"))
        assertTrue(ProfileSettingsSearch.tokenMatchScore("lnauage", "language") > 0)
        assertEquals(0, ProfileSettingsSearch.tokenMatchScore("kg", "kb"))
    }

    @Test
    fun boundedDistanceCountsSwapsAsOneEditAndStopsAtTheLimit() {
        assertEquals(0, ProfileSettingsSearch.boundedEditDistance("weight", "weight", 2))
        assertEquals(1, ProfileSettingsSearch.boundedEditDistance("weight", "wieght", 2))
        assertEquals(1, ProfileSettingsSearch.boundedEditDistance("body", "bosy", 2))
        assertEquals(3, ProfileSettingsSearch.boundedEditDistance("abcdef", "uvwxyz", 2))
        assertEquals(3, ProfileSettingsSearch.boundedEditDistance("ab", "abcdef", 2))
    }

    @Test
    fun titlesOutrankKeywordsAndDiacriticsAreFolded() {
        assertEquals(WeightUnit, rank("weight unit").first())
        assertEquals(WeightUnit, rank("KG").first())
        assertEquals(ExportData, rank("csv export").first())
        assertEquals(listOf("cafe"), ProfileSettingsSearch.words("Café"))
    }

    @Test
    fun unrelatedAndFillerQueriesFindNothing() {
        assertTrue(rank("unfindable test string").isEmpty())
        assertTrue(rank("   ").isEmpty())
        assertTrue(rank("please").isEmpty())
    }
}
