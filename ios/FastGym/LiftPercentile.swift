import Foundation

enum LiftPercentile: String {
    case squat, deadlift
    case bench = "bench-press"
    case frontSquat = "front-squat"
    case sumo = "sumo-deadlift"
    case clean = "power-clean"
    case incline = "incline-bench-press"
    case overhead = "overhead-press"
    case pushPress = "push-press"
    case snatchPress = "snatch-press"
    case pendlay = "pendlay-row"
    case pullUp = "pull-up"
    case chinUp = "chin-up"
    case dip

    var hasCompetition: Bool { self == .squat || self == .bench || self == .deadlift }

    var includesBodyWeight: Bool { self == .pullUp || self == .chinUp || self == .dip }

    init?(name: String, equipment: String) {
        let normalized = name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if equipment == "calisthenics" || equipment == "general" {
            if let bodyweightLift = Self.bodyweightLift(normalized) {
                self = bodyweightLift
                return
            }
        }
        guard equipment == "barbell" || equipment == "general" else { return nil }
        let movement = normalized.hasPrefix("barbell ") ? String(normalized.dropFirst(8)) : normalized
        switch movement {
        case "squat", "back squat": self = .squat
        case "bench press", "flat bench press": self = .bench
        case "deadlift", "conventional deadlift": self = .deadlift
        case "front squat": self = .frontSquat
        case "sumo deadlift": self = .sumo
        case "power clean": self = .clean
        case "incline bench press": self = .incline
        case "overhead press", "standing overhead press", "military press": self = .overhead
        case "push press": self = .pushPress
        case "snatch press": self = .snatchPress
        case "pendlay row": self = .pendlay
        default: return nil
        }
    }

    private static func bodyweightLift(_ name: String) -> Self? {
        switch name.replacingOccurrences(of: "-", with: " ") {
        case "pull up", "pull ups", "pullup", "pullups", "weighted pull up", "weighted pull ups": .pullUp
        case "chin up", "chin ups", "chinup", "chinups", "weighted chin up", "weighted chin ups": .chinUp
        case "dip", "dips", "weighted dip", "weighted dips", "parallel bar dips": .dip
        default: nil
        }
    }

    enum Population: String, Codable {
        case gym = "Gym lifters"
        case competition = "Raw powerlifting meets"

        var source: String {
            switch self {
            case .gym: "Symmetric Strength (self-reported)"
            case .competition: "OpenPowerlifting (judged meet results)"
            }
        }
    }

    enum Sex: String, CaseIterable, Codable {
        case female, male
    }

    struct Result: Codable, Equatable {
        let percentile: Double
        let sampleSize: Int
        let population: String

        var isValid: Bool { (0...100).contains(percentile) && sampleSize > 0 }
    }

    struct Response: Decodable {
        let success: Bool
        let gym: Result?
        let verified: Result?

        func result(for population: Population, allAges: Response? = nil) -> Result? {
            let result = population == .gym ? gym : verified
            let expected = population == .gym ? "self_reported_gym" : "verified_competition"
            guard let result, result.isValid, result.population == expected else { return nil }
            // The provider can silently return the all-ages cohort when age data is sparse.
            if let allAges {
                guard let baseline = allAges.gym, baseline.isValid,
                      baseline.population == expected, result.sampleSize < baseline.sampleSize else { return nil }
            }
            return result
        }
    }

    static let attribution = URL(string: "https://fitnessvolt.com/strength-standards/strength-data/")!

    struct Estimate: Equatable {
        let pounds: Double
        let workoutDate: Date
    }

    func latestEstimate(_ history: [HistorySession], bodyWeightLb: Double?) -> Estimate? {
        let baseWeight = includesBodyWeight ? (bodyWeightLb ?? 0) : 0
        guard baseWeight.isFinite, !includesBodyWeight || baseWeight > 0 else { return nil }
        return history.sorted { $0.date > $1.date }.lazy.compactMap { workout -> Estimate? in
            let pounds = workout.sets.lazy
                .filter { $0.kind == "strength" && (1...10).contains($0.reps) && $0.weight.isFinite && $0.weight >= 0 }
                .map { OneRepMax.estimate(weight: baseWeight + $0.weight, reps: $0.reps) }
                .filter { $0.isFinite && $0 > 0 }
                .max()
            return pounds.map { Estimate(pounds: $0, workoutDate: workout.date) }
        }.first
    }

    struct Input: Codable, Equatable {
        let sex: Sex
        let bodyWeight: Double
        let maxWeight: Double
        let unit: WeightUnit
        let population: Population
        let age: Int?
    }

    func compare(_ input: Input) async throws -> Result? {
        let age = input.population == .gym ? input.age : nil
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        async let ranked = fetch(session: session, input: input, age: age)
        if age != nil {
            async let allAges = fetch(session: session, input: input, age: nil)
            let (response, baseline) = try await (ranked, allAges)
            return response.result(for: input.population, allAges: baseline)
        }
        return try await ranked.result(for: input.population)
    }

    private func fetch(session: URLSession, input: Input, age: Int?) async throws -> Response {
        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = "fitnessvolt.com"
        endpoint.path = "/wp-json/rpe-training/v1/public/rank"
        endpoint.queryItems = [
            URLQueryItem(name: "lift", value: rawValue),
            URLQueryItem(name: "sex", value: input.sex.rawValue),
            URLQueryItem(name: "bw", value: String(input.bodyWeight)),
            URLQueryItem(name: "e1rm", value: String(input.maxWeight)),
            URLQueryItem(name: "unit", value: input.unit.rawValue),
        ]
        if let age { endpoint.queryItems?.append(URLQueryItem(name: "age", value: String(age))) }
        guard let url = endpoint.url else { throw URLError(.badURL) }
        let request = URLRequest(url: url, timeoutInterval: 12)
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let decoded = try decoder.decode(Response.self, from: data)
        guard decoded.success else { throw URLError(.badServerResponse) }
        return decoded
    }
}

/// What the account already knows, used to prefill the sheet: the profile's
/// body-map anatomy (`users:me` `gender`, the only sex-like field the profile
/// stores) and the latest weigh-in (`home:weightProgress`). The app stores no
/// birthday or age, and Apple Health is not read for body mass.
struct LiftPercentileProfile: Equatable {
    var sex: LiftPercentile.Sex?
    var bodyWeightLb: Double?

    init(sex: LiftPercentile.Sex? = nil, bodyWeightLb: Double? = nil) {
        self.sex = sex
        self.bodyWeightLb = bodyWeightLb
    }

    init(gender: String?, latestWeightLb: Double?) {
        let normalized = gender?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.init(
            sex: normalized.flatMap(LiftPercentile.Sex.init(rawValue:)),
            bodyWeightLb: latestWeightLb.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        )
    }
}

struct LiftPercentilePreferences: Codable, Equatable {
    struct ManualMax: Codable, Equatable {
        let pounds: Double
        let workoutDate: Date?

        func superseded(by estimate: LiftPercentile.Estimate?) -> Bool {
            guard let estimate else { return false }
            return workoutDate.map { estimate.workoutDate > $0 } ?? true
        }
    }

    struct Comparison: Codable, Equatable {
        let input: LiftPercentile.Input
        let result: LiftPercentile.Result
    }

    struct Exercise: Codable, Equatable {
        var population: LiftPercentile.Population = .gym
        var manualMax: ManualMax?
        var comparison: Comparison?
    }

    var sex: LiftPercentile.Sex?
    var age: Int?
    var bodyWeightLb: Double?
    var exercises: [String: Exercise] = [:]

    /// A category chosen in this sheet wins; otherwise the profile's.
    func prefilledSex(from profile: LiftPercentileProfile) -> LiftPercentile.Sex? {
        sex ?? profile.sex
    }

    static func load(account: String?, defaults: UserDefaults = .standard) -> Self {
        guard let account, let data = defaults.data(forKey: key(account)) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    func save(account: String?, defaults: UserDefaults = .standard) {
        guard let account, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key(account))
    }

    static func remove(account: String?, defaults: UserDefaults = .standard) {
        if let account { defaults.removeObject(forKey: key(account)) }
    }

    private static func key(_ account: String) -> String { "FastGym.liftPercentile.\(account)" }
}

extension LiftPercentile {
    /// Pounds as the sheet writes them in a field, in the shown unit.
    static func weightText(_ pounds: Double, unit: WeightUnit, digits: Int = 4) -> String {
        unit.display(pounds: pounds).formatted(
            .number.precision(.fractionLength(0...digits)).grouping(.never).locale(AppLanguage.locale)
        )
    }

    /// A field's text as a positive number in the shown unit, or nil.
    static func number(_ text: String, unit: WeightUnit) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: AppLanguage.locale.decimalSeparator ?? ".", with: ".")
        guard let value = Double(cleaned), value.isFinite, value > 0, unit.pounds(fromDisplayed: value).isFinite else { return nil }
        return value
    }

    /// The comparison the sheet would open with, built from what's already known:
    /// answers saved in the sheet, the profile's sex category and latest weigh-in,
    /// and the best recent set. Nil while any required input is missing.
    /// Matches the sheet's own fields digit for digit, so a result cached by
    /// either one is reused by the other.
    func automaticInput(unit: WeightUnit, saved: LiftPercentilePreferences, exerciseID: String,
                        profile: LiftPercentileProfile, history: [HistorySession]) -> Input? {
        guard let sex = saved.prefilledSex(from: profile) else { return nil }
        let bodyText = profile.bodyWeightLb.map { Self.weightText($0, unit: unit, digits: 2) }
            ?? saved.bodyWeightLb.map { Self.weightText($0, unit: unit) }
        guard let bodyText, let body = Self.number(bodyText, unit: unit) else { return nil }
        let exercise = saved.exercises[exerciseID]
        let estimate = latestEstimate(history, bodyWeightLb: unit.pounds(fromDisplayed: body))
        let manual = exercise?.manualMax.flatMap {
            $0.superseded(by: latestEstimate(history, bodyWeightLb: saved.bodyWeightLb)) ? nil : $0
        }
        let maxText = manual.map { Self.weightText($0.pounds, unit: unit) }
            ?? estimate.map { Self.weightText($0.pounds, unit: unit, digits: 1) }
        guard let maxText, let max = Self.number(maxText, unit: unit) else { return nil }
        let population = hasCompetition ? exercise?.population ?? .gym : .gym
        let age = population == .gym ? saved.age.flatMap { (18...80).contains($0) ? $0 : nil } : nil
        return .init(sex: sex, bodyWeight: body, maxWeight: max, unit: unit, population: population, age: age)
    }
}
