import Foundation

/// A presentation value for logged sets and plan targets. Loads are in pounds
/// and distances in miles, matching the workout models.
struct SetSummary {
    struct Set: Equatable {
        var reps: Double? = nil
        var repsMax: Double? = nil
        var weightLb: Double? = nil
        var seconds: Double? = nil
        var minutes: Double? = nil
        var miles: Double? = nil
        var percent: Double? = nil
        var warmup = false
        var note: String? = nil
    }

    struct Run: Equatable {
        var text: String
        var isValue = false
    }

    struct Entry: Equatable {
        var runs: [Run]
        var spoken: String
        var text: String { runs.map(\.text).joined() }
    }

    let entries: [Entry]

    init(entries: [Entry]) {
        self.entries = entries
    }

    static func entry(_ set: Set, count: Int) -> Entry {
        Format(unit: .current, locale: AppLanguage.locale, ukrainian: AppLanguage.usesUkrainian, showsNotes: true)
            .entry(set, count: count)
    }

    init(
        _ sets: [Set], collapse: Bool = false, empty: String? = nil, showsNotes: Bool = true,
        unit: WeightUnit = .current, locale: Locale = AppLanguage.locale,
        ukrainian: Bool = AppLanguage.usesUkrainian
    ) {
        let format = Format(unit: unit, locale: locale, ukrainian: ukrainian, showsNotes: showsNotes)
        var groups: [(set: Set, count: Int)] = []
        for set in sets {
            if collapse, let last = groups.indices.last, groups[last].set == set {
                groups[last].count += 1
            } else {
                groups.append((set, 1))
            }
        }
        entries = groups.isEmpty && empty != nil
            ? [.init(runs: [.init(text: empty ?? "")], spoken: empty ?? "")]
            : groups.map { format.entry($0.set, count: $0.count) }
    }

    /// For plain text and sharing. UI renderers keep the nonbreaking spaces.
    var text: String { entries.map(\.text).joined(separator: ", ").replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{200A}", with: " ").replacingOccurrences(of: "\u{2009}", with: " ").replacingOccurrences(of: "\u{2060}", with: "") }
    var accessibilityLabel: String { entries.map(\.spoken).joined(separator: ", ") }

    private struct Format {
        let unit: WeightUnit
        let locale: Locale
        let ukrainian: Bool
        let showsNotes: Bool

        func number(_ value: Double) -> String {
            (value.isFinite ? value : 0).formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(locale))
        }

        func quantity(_ value: Double, _ english: (String, String), _ uk: (String, String, String), fractional: String? = nil) -> String {
            let spokenUnit = ukrainian && value.rounded() != value ? fractional ?? uk.1 : noun(value, english, uk)
            return number(value) + " " + spokenUnit
        }

        func noun(_ value: Double, _ english: (String, String), _ uk: (String, String, String)) -> String {
            guard let whole = Int(exactly: value) else { return ukrainian ? uk.1 : english.1 }
            return AppLanguage.countUnit(whole, english: english, ukrainian: uk, usesUkrainian: ukrainian)
        }

        func entry(_ set: Set, count: Int) -> Entry {
            let space = "\u{00A0}"
            var runs: [Run] = []
            var spoken: [String] = []
            func append(_ value: String, _ unit: String) {
                runs.append(.init(text: value, isValue: true))
                if !unit.isEmpty { runs.append(.init(text: "\u{2060}\u{200A}\u{2060}" + unit)) }
            }
            func separator() {
                if !runs.isEmpty { runs.append(.init(text: space + "·" + space)) }
            }
            func appendWeight() {
                guard let pounds = set.weightLb, pounds > 0 else { return }
                if set.reps != nil {
                    // Hair-width, unbreakable gaps keep "6 @ 135 lb" tight and on one
                    // line; the "@" glyph's own side bearings supply the rest of the gap.
                    let hair = "\u{2060}\u{200A}\u{2060}"
                    runs.append(.init(text: hair + "@" + hair))
                } else {
                    separator()
                }
                let load = unit.display(pounds: pounds)
                append(number(load), ukrainian && unit == .kilograms ? "кг" : unit.rawValue)
                let weight = unit == .pounds
                    ? quantity(load, ("pound", "pounds"), ("фунт", "фунти", "фунтів"), fractional: "фунта")
                    : quantity(load, ("kilogram", "kilograms"), ("кілограм", "кілограми", "кілограмів"), fractional: "кілограма")
                if set.reps != nil {
                    spoken[0] += (ukrainian ? " з вагою " : " at ") + weight
                } else if set.seconds != nil || set.minutes != nil || set.miles != nil, let index = spoken.indices.last {
                    spoken[index] += (ukrainian ? " з вагою " : " with ") + weight
                } else {
                    spoken.append(weight)
                }
            }
            if let reps = set.reps {
                let max = set.repsMax.flatMap { $0 > reps ? $0 : nil }
                let range = max.map { "\u{2060}–\u{2060}" + number($0) } ?? ""
                let repsWord = noun(max ?? reps, ("rep", "reps"), ("повторення", "повторення", "повторень"))
                let spokenReps = number(reps) + (max.map { (ukrainian ? " до " : " to ") + number($0) } ?? "") + " " + repsWord
                append(number(reps) + range, (set.weightLb ?? 0) > 0 ? "" : (ukrainian ? "повт." : repsWord))
                spoken.append(spokenReps)
            }
            if set.reps != nil { appendWeight() }
            if let seconds = set.seconds {
                separator()
                if let whole = Int(exactly: seconds), whole >= 60 {
                    let minutes = whole / 60, remainder = whole % 60
                    append("\(minutes):\(String(format: "%02d", remainder))", "")
                    spoken.append(quantity(Double(minutes), ("minute", "minutes"), ("хвилина", "хвилини", "хвилин"), fractional: "хвилини"))
                    if remainder > 0 {
                        spoken[spoken.count - 1] += " " + quantity(Double(remainder), ("second", "seconds"), ("секунда", "секунди", "секунд"), fractional: "секунди")
                    }
                } else {
                    append(number(seconds), ukrainian ? "с" : "s")
                    spoken.append(quantity(seconds, ("second", "seconds"), ("секунда", "секунди", "секунд"), fractional: "секунди"))
                }
            }
            if let minutes = set.minutes {
                separator()
                append(number(minutes), ukrainian ? "хв" : "min")
                spoken.append(quantity(minutes, ("minute", "minutes"), ("хвилина", "хвилини", "хвилин"), fractional: "хвилини"))
            }
            if let miles = set.miles {
                separator()
                append(number(miles), ukrainian ? "милі" : "mi")
                spoken.append(quantity(miles, ("mile", "miles"), ("миля", "милі", "миль"), fractional: "милі"))
            }
            if set.reps == nil { appendWeight() }
            if let percent = set.percent {
                separator()
                append(number(percent), "%")
                spoken.append(quantity(percent, ("percent", "percent"), ("відсоток", "відсотки", "відсотків"), fractional: "відсотка"))
            }
            if runs.isEmpty {
                let target = ukrainian ? "Запланований підхід" : "Planned set"
                runs.append(.init(text: target))
                spoken.append(target)
            }
            if count > 1 {
                runs.insert(contentsOf: [.init(text: number(Double(count)), isValue: true), .init(text: space + "×" + space)], at: 0)
            }
            if set.warmup {
                let warmup = ukrainian ? "Розминка" : "Warm-up"
                runs.append(.init(text: " · " + warmup))
                spoken.append(warmup)
            }
            if showsNotes, let note = set.note, !note.isEmpty {
                runs.append(.init(text: " · " + note))
                spoken.append(note)
            }
            let prefix = count > 1 ? quantity(Double(count), ("set", "sets"), ("підхід", "підходи", "підходів")) + ": " : ""
            return Entry(runs: runs, spoken: prefix + spoken.joined(separator: ", "))
        }
    }
}
