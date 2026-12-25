import SwiftUI
import UIKit

/// The five looks, from the cleanest to the most detailed.
enum ScrubDesign: Int, CaseIterable, Identifiable, Codable {
    case pill = 1, bubble, hints, ruler, detailed

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .pill: "Pill only"
        case .bubble: "Value bubble"
        case .hints: "Bubble + steps"
        case .ruler: "Bubble + ruler"
        case .detailed: "Detailed panel"
        }
    }

    var summary: String {
        switch self {
        case .pill: "No popup. The pill grows and the number changes in place, with a small step label under it."
        case .bubble: "A small glass bubble above the finger with just the number and unit."
        case .hints: "The bubble adds − and + labels for the current step, lighting up on the side you're dragging."
        case .ruler: "Number and step labels over a ruler: a camera-style strip, or Fast Gym's labelled ruler with Legacy ruler on."
        case .detailed: "A full-width panel: number, ruler, every step size with the current one marked, and a speed meter."
        }
    }
}

/// A starting point mixing a design and a sensitivity model.
struct ScrubPreset: Identifiable {
    let name: String
    let design: ScrubDesign
    let model: SensitivityModel
    let tuning: ScrubTuning
    var id: String { name }

    static let fastGym = ScrubPreset(name: "Fast Gym today", design: .ruler, model: .depth,
                                    tuning: ScrubTuning(bandSpacing: 46, dropFineStep: false))

    static let all: [ScrubPreset] = [
        fastGym,
        ScrubPreset(name: "Height lanes", design: .ruler, model: .depth, tuning: ScrubTuning(bandSpacing: 78, bandGrowth: 0.85, bandSlack: 16)),
        ScrubPreset(name: "Calm", design: .bubble, model: .fixed, tuning: ScrubTuning(pointsPerStep: 24)),
        ScrubPreset(name: "Flick", design: .hints, model: .speed, tuning: ScrubTuning(pointsPerStep: 14, speedThreshold: 380, speedSpread: 1.7)),
        ScrubPreset(name: "Precise", design: .pill, model: .precision, tuning: ScrubTuning(pointsPerStep: 12, bandSpacing: 40, bothDirections: true)),
        ScrubPreset(name: "Everything", design: .detailed, model: .hybrid, tuning: ScrubTuning()),
    ]
}

/// How the height lanes are drawn, from the cleanest to the richest.
enum LaneStyle: Int, CaseIterable, Identifiable, Codable {
    case tag, dots, rail, labels, sheet

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .tag: "Tag"
        case .dots: "Dots"
        case .rail: "Rail"
        case .labels: "Labels"
        case .sheet: "Sheet"
        }
    }

    var summary: String {
        switch self {
        case .tag: "One chip beside the finger with the current step, and a tiny tick at the screen edge where each lane starts."
        case .dots: "A dot per lane down the left edge; the current one grows and shows its step."
        case .rail: "A thin segmented line down the left edge; the current segment thickens and shows its step."
        case .labels: "Every step's label at its height, no lines; the current one filled."
        case .sheet: "A soft sheet behind the lanes, hairlines between them, the current lane tinted."
        }
    }
}

/// How the Tag lane style's chip looks.
enum TagLook: Int, CaseIterable, Identifiable, Codable {
    case glass, tinted, filled

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .glass: "Glass"
        case .tinted: "Tinted glass"
        case .filled: "Filled"
        }
    }
}

/// How a number changes from one value to the next.
enum TextAnimation: Int, CaseIterable, Identifiable, Codable {
    case roll, slide, blur, fade, instant

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .roll: "Roll"
        case .slide: "Slide"
        case .blur: "Blur"
        case .fade: "Fade"
        case .instant: "Instant"
        }
    }

    var summary: String {
        switch self {
        case .roll: "Only the digits that change roll."
        case .slide: "The whole number slides like a ticker: up when it grows, down when it shrinks."
        case .blur: "The old number blurs out as the new one sharpens in, with a slight scale."
        case .fade: "A quick cross-fade."
        case .instant: "No animation; the number just changes."
        }
    }
}

/// How the pill and the popup share the value while scrubbing.
struct ScrubDisplay: Codable, Equatable {
    /// The − and + step labels beside the number in designs 3 and 4.
    var stepHints = true
    /// While a popup shows the value, the pill shows "–" instead of repeating it.
    var dashInPill = false
    /// Size the pill and the popup number for the widest value with as many
    /// digits, so adding 2.5 doesn't shift anything sideways.
    var steadyWidth = true
    var laneStyle: LaneStyle = .rail
    var popupTextAnimation: TextAnimation = .instant
    /// The earlier Fast Gym ruler (labels, needle below) instead of the
    /// camera-style strip.
    var legacyRuler = false
    // The Tag lane style.
    var tagLook: TagLook = .glass
    /// Distance from the screen's left edge to the chip.
    var tagInset: Double = 24
    var tagTicks = true
    /// Small quick nudges change the pill in place; the popup and lanes
    /// only open once the drag goes further or lasts longer.
    var quietNudges = true
    /// Steps the drag has to cover before the popup opens.
    var revealSteps: Double = 3
    /// Seconds of dragging before the popup opens anyway.
    var revealDelay: Double = 0.2

    init() {}

    static let fastGym: Self = {
        var display = Self()
        display.stepHints = false
        display.steadyWidth = false
        display.laneStyle = .tag
        display.tagInset = 32
        display.revealSteps = 8
        display.revealDelay = 0.3
        return display
    }()

    private enum LegacyKeys: String, CodingKey { case textAnimation }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stepHints = (try? c.decodeIfPresent(Bool.self, forKey: .stepHints)) ?? true
        dashInPill = (try? c.decodeIfPresent(Bool.self, forKey: .dashInPill)) ?? false
        steadyWidth = (try? c.decodeIfPresent(Bool.self, forKey: .steadyWidth)) ?? true
        laneStyle = (try? c.decodeIfPresent(LaneStyle.self, forKey: .laneStyle)) ?? .rail
        let legacy = try? decoder.container(keyedBy: LegacyKeys.self).decode(TextAnimation.self, forKey: .textAnimation)
        popupTextAnimation = (try? c.decodeIfPresent(TextAnimation.self, forKey: .popupTextAnimation))
            ?? (legacy == .roll ? nil : legacy) ?? .instant
        legacyRuler = (try? c.decodeIfPresent(Bool.self, forKey: .legacyRuler)) ?? false
        quietNudges = (try? c.decodeIfPresent(Bool.self, forKey: .quietNudges)) ?? true
        tagLook = (try? c.decodeIfPresent(TagLook.self, forKey: .tagLook)) ?? .glass
        tagInset = (try? c.decodeIfPresent(Double.self, forKey: .tagInset)) ?? 24
        tagTicks = (try? c.decodeIfPresent(Bool.self, forKey: .tagTicks)) ?? true
        revealSteps = (try? c.decodeIfPresent(Double.self, forKey: .revealSteps)) ?? 3
        revealDelay = (try? c.decodeIfPresent(Double.self, forKey: .revealDelay)) ?? 0.2
    }
}

@Observable
final class LabSettings {
    var design: ScrubDesign { didSet { save() } }
    var model: SensitivityModel { didSet { save() } }
    var tuning: ScrubTuning { didSet { save() } }
    var weightUnit: ScrubUnit { didSet { save() } }
    var display: ScrubDisplay { didSet { save() } }

    private struct Stored: Codable {
        var design: ScrubDesign
        var model: SensitivityModel
        var tuning: ScrubTuning
        var weightUnit: ScrubUnit
        var display: ScrubDisplay?
    }

    private static let key = "ScrubLab.settings"

    init() {
        let stored = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        design = stored?.design ?? .ruler
        model = stored?.model ?? .depth
        tuning = stored?.tuning ?? ScrubPreset.fastGym.tuning
        weightUnit = stored?.weightUnit ?? .pounds
        display = stored?.display ?? .fastGym
    }

    func apply(_ preset: ScrubPreset) {
        design = preset.design
        model = preset.model
        tuning = preset.tuning
        if preset.id == ScrubPreset.fastGym.id { display = .fastGym }
    }

    private func save() {
        let stored = Stored(design: design, model: model, tuning: tuning, weightUnit: weightUnit, display: display)
        if let data = try? JSONEncoder().encode(stored) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

/// Same feel as Fast Gym: a tick per step, firmer at round numbers and
/// milestones, a bump when the step size changes and a thud at an end.
@MainActor
final class ScrubHaptics {
    private let selection = UISelectionFeedbackGenerator()
    private let round = UIImpactFeedbackGenerator(style: .medium)
    private let landmark = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let wall = UIImpactFeedbackGenerator(style: .heavy)
    private var lastTick: TimeInterval = 0
    var enabled = true
    var tickGap: Double = 0.03

    func prepare() {
        guard enabled else { return }
        [round, landmark, soft].forEach { $0.prepare() }
        selection.prepare()
    }

    /// A firmer tap on press, so it's clear the value is grabbed.
    func begin() { if enabled { round.impactOccurred(intensity: 0.9) } }
    func end() { if enabled { soft.impactOccurred(intensity: 0.4) } }
    func hitLimit() { if enabled { wall.impactOccurred(intensity: 0.8) } }

    func levelChanged(bigger: Bool) {
        guard enabled else { return }
        if bigger { landmark.impactOccurred(intensity: 0.7) } else { soft.impactOccurred(intensity: 0.7) }
    }

    func step(_ emphasis: ScrubUnit.Emphasis, at time: TimeInterval) {
        guard enabled else { return }
        switch emphasis {
        case .landmark: landmark.impactOccurred(intensity: 1)
        case .round: round.impactOccurred(intensity: 0.75)
        case .tick:
            if time - lastTick > tickGap { selection.selectionChanged() }
        }
        lastTick = time
        prepare()
    }
}
