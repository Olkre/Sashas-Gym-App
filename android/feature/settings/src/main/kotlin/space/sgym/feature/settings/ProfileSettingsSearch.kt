package space.sgym.feature.settings

import java.text.Normalizer

/** Every row on Profile that search can find (iOS `ProfileSettingRow`). */
enum class ProfileSettingRow(val title: String, val summary: String? = null, internal val keywords: String = "") {
    YearlyActivity("Year in training", "Workouts, active days, and streaks", "year review annual recap stats calendar історія рік календар статистика"),
    Badges("Badges", "Achievements from workouts, streaks, and volume", "awards milestones trophies відзнаки нагороди"),
    BodyWeight("Body weight", "Log measurements and see your trend", "bodyweight weight weigh in weigh-in weighin scale body mass bmi trend history log measurements profile вага вимірювання"),
    ThousandClub("1000 club", keywords = "1000 pound total squat bench deadlift силові"),
    OneRepMax("1RM calculator", "Estimate your max or reps at a weight", "one rep max epley estimate strength максимум повторення"),
    Exercises("Exercises", keywords = "library catalog movement каталог вправи"),
    Privacy("Private profile", keywords = "privacy hide workouts public visibility leaderboard приватність приховати публічний"),
    Community("Community", keywords = "friends followers following leaderboard друзі спільнота"),
    Connections("Followers and following", keywords = "friends followers following people друзі підписники"),
    Language("Language", keywords = "localization English Ukrainian system мова англійська українська"),
    WeightUnit("Weight unit", keywords = "bodyweight body weight weight bmi kg kgs kilograms lb lbs pounds units metric imperial одиниці кілограми кг фунти"),
    Anatomy("Body-map anatomy", keywords = "body map male female gender sex muscle anatomy анатомія стать чоловіча жіноча"),
    Ai("AI features", "Coach, workout planning, and exercise generation on this device", "artificial intelligence disable enable model assistant coach ШІ штучний інтелект тренер"),
    WeeklyTargets("Weekly targets", keywords = "muscle goals set volume weekly цілі м'язи підходи"),
    TrainingSetup("Training setup", keywords = "onboarding equipment schedule training preferences height weight bodyweight bmi обладнання графік"),
    CoachMemory("Coach memory", keywords = "personalization training notes remember forget пам'ять тренер нотатки"),
    ActivityColor("Activity color", keywords = "accent tint theme chart body map custom hex blue green pink purple колір тема акцент"),
    RestReminder("Rest timer", keywords = "break pause timer alert notifications sound сповіщення відпочинок перерва таймер"),
    StreakReminder("Streak reminder", keywords = "streak alert notifications risk сповіщення серія нагадування"),
    WeeklyTargetReminder("Weekly target nudge", keywords = "Thursday alert notifications goals nudge сповіщення щотижневі цілі нагадування"),
    ImportData("Import data", "Review an SGym CSV or JSON export", "upload migrate transfer restore screenshots history apple notes імпорт перенесення"),
    ExportData("Export data", keywords = "download backup CSV JSON share history експорт резервна копія завантажити"),
    Advanced("Advanced settings", "AI usage, MCP connections, sign-in options, environment", "mcp tokens environment developer usage sign in linked розширені"),
    Policies("Data & Privacy Policy", keywords = "legal terms privacy policy storage collection GDPR конфіденційність політика дані"),
    SignOut("Sign out", keywords = "log out logout switch account signoff вийти вихід змінити акаунт"),
    Delete("Delete account", keywords = "erase remove permanently close account GDPR видалити обліковий запис"),
    DisplayName("Display name", keywords = "edit rename username profile name ім'я профіль"),
    ProfilePhoto("Profile photo", keywords = "picture avatar image change upload аватар фото зображення"),
}

/** Ranks rows for a typed query the way iOS `ProfileSettingsSearch` does. */
object ProfileSettingsSearch {
    private val fillerWords = setOf(
        "change", "set", "turn", "enable", "disable", "find", "to", "my", "the", "please", "on", "off",
        "змінити", "увімкнути", "вимкнути",
    )

    internal const val MATCH_EXACT = 100
    internal const val MATCH_PLURAL = 90
    internal const val MATCH_PREFIX = 70
    internal const val MATCH_SUBSTRING = 45
    internal const val MATCH_FUZZY = 30
    internal const val MATCH_FUZZY_PREFIX = 18
    internal const val MATCH_SUBSEQUENCE = 8

    private const val FIELD_TITLE = 20
    private const val FIELD_KEYWORDS = 8
    private const val FIELD_CONTEXT = 0

    private val nonLetterOrDigit = Regex("[^\\p{L}\\p{N}]+")
    private val combiningMarks = Regex("\\p{Mn}+")

    /**
     * Every typed word has to match somewhere in the row; title matches beat keyword matches beat
     * description matches.
     */
    fun rank(candidates: List<Pair<ProfileSettingRow, String?>>, query: String): List<ProfileSettingRow> {
        val terms = words(query).filterNot { it in fillerWords }
        if (terms.isEmpty()) return emptyList()
        val phrase = terms.joinToString(" ")
        val squashed = terms.joinToString("")
        return candidates.mapIndexedNotNull { index, (row, section) ->
            val titles = words(row.title)
            val context = listOfNotNull(row.summary, section).flatMap(::words)
            val fields = listOf(
                (titles + adjacentJoins(titles)) to FIELD_TITLE,
                words(row.keywords) to FIELD_KEYWORDS,
                context to FIELD_CONTEXT,
            )
            var score = 0
            for (term in terms) {
                var best = 0
                for ((tokens, bonus) in fields) {
                    for (token in tokens) {
                        val match = tokenMatchScore(term, token)
                        if (match > 0 && match + bonus > best) best = match + bonus
                    }
                }
                if (best == 0) return@mapIndexedNotNull null
                score += best
            }
            val fullTitle = titles.joinToString(" ")
            score += when {
                fullTitle == phrase || titles.joinToString("") == squashed -> 100
                fullTitle.startsWith(phrase) -> 40
                else -> 0
            }
            Triple(index, row, score)
        }
            .sortedWith(compareByDescending<Triple<Int, ProfileSettingRow, Int>> { it.third }.thenBy { it.first })
            .map { it.second }
    }

    /** Lowercases and strips diacritics, then splits into letter/digit tokens. */
    internal fun words(text: String): List<String> =
        combiningMarks.replace(Normalizer.normalize(text.lowercase(), Normalizer.Form.NFD), "")
            .split(nonLetterOrDigit)
            .filter { it.isNotEmpty() }

    /** Typos allowed for a typed word: none under 3 letters, one up to 4, two beyond. */
    internal fun maxEdits(length: Int): Int = when {
        length < 3 -> 0
        length <= 4 -> 1
        else -> 2
    }

    /** How well one typed word matches one indexed word: exact > prefix > substring > fuzzy > subsequence. */
    internal fun tokenMatchScore(term: String, token: String): Int {
        if (term == token) return MATCH_EXACT
        if (term.length > 3 && term.endsWith("s") && term.dropLast(1) == token) return MATCH_PLURAL
        if (token.startsWith(term)) return MATCH_PREFIX
        if (term.length >= 3 && token.contains(term)) return MATCH_SUBSTRING
        val limit = maxEdits(term.length)
        if (limit > 0) {
            val distance = boundedEditDistance(token, term, limit)
            if (distance <= limit) return MATCH_FUZZY - distance * 5
            if (term.length >= 4 && token.length > term.length) {
                val typedPrefix = boundedEditDistance(token.substring(0, term.length), term, limit)
                if (typedPrefix <= limit) return MATCH_FUZZY_PREFIX - typedPrefix * 4
            }
        }
        if (term.length >= 3 && term[0] == token[0] && token.length <= term.length * 2 && isSubsequence(term, token)) {
            return MATCH_SUBSEQUENCE
        }
        return 0
    }

    private fun adjacentJoins(tokens: List<String>): List<String> =
        (0 until tokens.size - 1).map { tokens[it] + tokens[it + 1] }

    private fun isSubsequence(term: String, token: String): Boolean {
        var at = 0
        for (char in token) {
            if (char == term[at]) at += 1
            if (at == term.length) return true
        }
        return false
    }

    /**
     * Optimal-string-alignment Damerau-Levenshtein distance (insert, delete, substitute, swap two
     * neighbours), abandoning early. Returns `limit + 1` for anything farther than `limit`.
     */
    internal fun boundedEditDistance(a: String, b: String, limit: Int): Int {
        if (a == b) return 0
        val n = a.length
        val m = b.length
        if (kotlin.math.abs(n - m) > limit) return limit + 1
        var older = IntArray(m + 1)
        var previous = IntArray(m + 1) { it }
        var current = IntArray(m + 1)
        for (i in 1..n) {
            current[0] = i
            var rowBest = i
            for (j in 1..m) {
                var value = minOf(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + if (a[i - 1] == b[j - 1]) 0 else 1,
                )
                if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
                    value = minOf(value, older[j - 2] + 1)
                }
                current[j] = value
                if (value < rowBest) rowBest = value
            }
            if (rowBest > limit) return limit + 1
            val recycled = older
            older = previous
            previous = current
            current = recycled
        }
        return minOf(previous[m], limit + 1)
    }
}
