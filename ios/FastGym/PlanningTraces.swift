import UIKit

/// The "Plan this session" thinking view's lines and pacing, shared by the
/// workout screen, Home and the Coach chat so every plan looks the same while
/// it is generated.
enum PlanningTraces {
    /// Short "thinking" lines from the user's real week, shown while the plan
    /// is generated: what's done, what's behind, and the longest gap.
    /// `sessionLength` adds the "45–75 min" line; Coach chat leaves it out
    /// because the user may have asked for a different length.
    @MainActor static func make(store: GymStore, sessionLength: Bool = true) -> [NSAttributedString] {
        let base: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: UIColor.secondaryLabel]
        let strong: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: UIColor.label]
        func line(_ parts: [(String, Bool)]) -> NSAttributedString {
            let text = NSMutableAttributedString()
            for (part, bold) in parts { text.append(NSAttributedString(string: part, attributes: bold ? strong : base)) }
            return text
        }
        func muscle(_ name: String) -> String {
            let localized = AppLanguage.text("muscle." + name)
            return localized == "muscle." + name ? name : localized
        }
        func list(_ items: [WeeklyTarget]) -> [(String, Bool)] {
            let nonbreakingSpace = "\u{00A0}"
            return items.enumerated().flatMap { index, item in
                // Keep each muscle and its set count together across line breaks.
                let name = muscle(item.name).replacingOccurrences(of: " ", with: nonbreakingSpace)
                let sets = "\(nonbreakingSpace)\(item.currentSets)/\(item.targetSets)"
                return (index > 0 ? [(" · ", false)] : []) + [(name, true), (sets, false)]
            }
        }
        var traces: [NSAttributedString] = []
        // "all" is the weekly total; counting it too would double every number.
        let targets = store.weeklyTargets.filter { $0.id != "all" && $0.targetSets > 0 }
        if !targets.isEmpty {
            let done = targets.reduce(0) { $0 + min($1.currentSets, $1.targetSets) }
            let total = targets.reduce(0) { $0 + $1.targetSets }
            traces.append(line([(AppLanguage.text("This week: "), false), ("\(done)", true), (String(format: AppLanguage.text(" of %d target sets done"), total), false)]))
            let trained = targets.filter { $0.currentSets > 0 }
                .sorted { Double($0.currentSets) / Double($0.targetSets) > Double($1.currentSets) / Double($1.targetSets) }
            traces.append(trained.isEmpty
                ? line([(AppLanguage.text("Nothing counted toward targets yet this week"), false)])
                : line([(AppLanguage.text("Trained: "), false)] + list(Array(trained.prefix(3)))))
            let behind = targets.filter { $0.currentSets < $0.targetSets }
                .sorted { ($0.targetSets - $0.currentSets) > ($1.targetSets - $1.currentSets) }
            if !behind.isEmpty { traces.append(line([(AppLanguage.text("Behind: "), false)] + list(Array(behind.prefix(3))))) }
            let now = Date().timeIntervalSince1970 * 1000
            if let stalest = behind.compactMap({ target in target.lastTrainedAt.map { (target, $0) } }).min(by: { $0.1 < $1.1 }) {
                let days = Int((now - stalest.1) / 86_400_000)
                if days >= 2 {
                    traces.append(line([(muscle(stalest.0.name), true), (String(format: AppLanguage.text(" last trained %d days ago"), days), false)]))
                }
            }
        }
        traces.append(line([(AppLanguage.text("Checking your last sets for progressive overload"), false)]))
        traces.append(line([(AppLanguage.text("Picking exercises from your library"), false)]))
        if sessionLength { traces.append(line([(AppLanguage.text("Fitting it into a 45–75 min session"), false)])) }
        return traces
    }
}

/// How long recent plans took on this device, so the planning progress bar
/// is paced by real generations instead of a guess.
enum PlanTiming {
    /// Coach chat plans read more data and write notes, so they're paced on their own.
    enum Kind: String { case session = "FastGym.planGenerationSeconds", coach = "FastGym.coachPlanGenerationSeconds" }

    static var expected: TimeInterval { expected(.session) }

    static func expected(_ kind: Kind) -> TimeInterval {
        let recent = (UserDefaults.standard.array(forKey: kind.rawValue) as? [Double]) ?? []
        guard !recent.isEmpty else { return kind == .coach ? 25 : 14 }
        let sorted = recent.sorted()
        return sorted[sorted.count / 2]
    }

    static func record(_ seconds: TimeInterval, _ kind: Kind = .session) {
        guard seconds > 1, seconds < 120 else { return }
        let recent = ((UserDefaults.standard.array(forKey: kind.rawValue) as? [Double]) ?? []) + [seconds]
        UserDefaults.standard.set(Array(recent.suffix(7)), forKey: kind.rawValue)
    }
}
