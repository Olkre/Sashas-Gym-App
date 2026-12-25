import UIKit

/// Where a plate-milestone badge's bar rests, which also says which lift it is.
enum StrengthBadgeSetting: String, CaseIterable {
    /// On the uprights of a flat bench.
    case bench
    /// On the J-hooks of a squat rack.
    case squatRack
    /// On a lifting platform.
    case floor
    /// On a pair of press stands.
    case pressRack

    init?(lift: String?) {
        switch lift {
        case "bench": self = .bench
        case "squat": self = .squatRack
        case "deadlift": self = .floor
        case "overhead_press": self = .pressRack
        default: return nil
        }
    }
}

/// Front view of a loaded bar in its setting, sized for a badge card. Pure
/// geometry: plates are squeezed thinner (never taller than the card) so even
/// six plates a side stay inside `size`.
struct StrengthBadgeLayout {
    struct Plate {
        let size: Double
        let rank: Int
        let rect: CGRect
        /// Already lifted: drawn filled; the rest are outlines.
        let loaded: Bool
    }

    let size: CGSize
    let setting: StrengthBadgeSetting
    let barY: CGFloat
    let shaft: CGRect
    let sleeves: [CGRect]
    let collars: [CGRect]
    let plates: [Plate]
    /// Top of the ground; the platform for deadlifts.
    let floorY: CGFloat

    static let margin: CGFloat = 1.5

    init(setting: StrengthBadgeSetting, plates perSide: [Double], loaded: Int, unit: WeightUnit = .pounds, size: CGSize) {
        self.size = size
        self.setting = setting
        let w = size.width, h = size.height
        let margin = Self.margin
        let ground = h - margin
        let full: CGFloat
        switch setting {
        case .floor:
            floorY = ground - max(2, h * 0.06)
            full = min(h * 0.8, floorY - margin)
            barY = floorY - full / 2
        case .bench:
            floorY = ground
            full = h * 0.6
            barY = h * 0.38
        case .squatRack:
            floorY = ground
            full = h * 0.56
            barY = h * 0.44
        case .pressRack:
            floorY = ground
            full = h * 0.56
            barY = h * 0.4
        }

        let barThickness = max(1.2, h * 0.045)
        let sleeveThickness = max(1.8, h * 0.075)
        let halfGrip = w * 0.2
        let collarWidth = max(1.2, w * 0.018)
        let collarHeight = max(4, h * 0.17)
        let sleeveStart = halfGrip + collarWidth
        let sleeveEnd = w / 2 - margin
        shaft = CGRect(x: w / 2 - halfGrip, y: barY - barThickness / 2, width: 2 * halfGrip, height: barThickness)
        sleeves = [
            CGRect(x: margin, y: barY - sleeveThickness / 2, width: sleeveEnd - sleeveStart, height: sleeveThickness),
            CGRect(x: w / 2 + sleeveStart, y: barY - sleeveThickness / 2, width: sleeveEnd - sleeveStart, height: sleeveThickness),
        ]
        collars = [
            CGRect(x: w / 2 - sleeveStart, y: barY - collarHeight / 2, width: collarWidth, height: collarHeight),
            CGRect(x: w / 2 + halfGrip, y: barY - collarHeight / 2, width: collarWidth, height: collarHeight),
        ]

        let gap: CGFloat = 0.5
        let ranks = perSide.map { PlateArt.rank($0, unit: unit) }
        let thicknesses = ranks.map { PlateArt.thickness(rank: $0) }.reduce(0, +)
        // Leave a sliver of sleeve past the outer plate.
        let room = sleeveEnd - sleeveStart - gap - 1.5 - gap * CGFloat(max(0, perSide.count - 1))
        let pointsPerThickness = thicknesses > 0 ? min(h * 0.12, max(0, room) / thicknesses) : 0
        var x = sleeveStart + gap
        var placed: [Plate] = []
        for (index, weight) in perSide.enumerated() {
            let rank = ranks[index]
            let width = max(0.8, PlateArt.thickness(rank: rank) * pointsPerThickness)
            let height = full * PlateArt.height(rank: rank)
            let y = barY - height / 2
            let isLoaded = index < loaded
            placed.append(Plate(size: weight, rank: rank, rect: CGRect(x: w / 2 - x - width, y: y, width: width, height: height), loaded: isLoaded))
            placed.append(Plate(size: weight, rank: rank, rect: CGRect(x: w / 2 + x, y: y, width: width, height: height), loaded: isLoaded))
            x += width + gap
        }
        plates = placed
    }

    /// Everything drawn, for checking that nothing leaves the card.
    var bounds: CGRect {
        (sleeves + collars + plates.map(\.rect) + [shaft]).reduce(CGRect.null) { $0.union($1) }
    }
}

/// The illustration on plate-milestone badge cards: the milestone's plates on a
/// bar in its setting. Earned badges show the plates in colour; unearned ones
/// are grey, with plates already lifted filled and the rest outlined.
enum StrengthBadgeArt {
    static let size = CGSize(width: 96, height: 44)
    private static let cache = NSCache<NSString, UIImage>()

    /// `nil` for badges that aren't a barbell weight; they keep their symbol.
    static func image(lift: String?, targetLb: Double, reachedLb: Double, earned: Bool, scale: CGFloat) -> UIImage? {
        let bar = BarbellPlates.standardBar(for: .pounds)
        guard let setting = StrengthBadgeSetting(lift: lift), targetLb.isFinite, targetLb > bar else { return nil }
        let plates = BarbellPlates.perSide(total: targetLb, unit: .pounds)
        let loaded = earned ? plates.count : BarbellPlates.loadedCount(plates, bar: bar, reached: reachedLb)
        let key = "\(setting.rawValue)|\(targetLb)|\(loaded)|\(earned)|\(scale)" as NSString
        if let hit = cache.object(forKey: key) { return hit }

        let layout = StrengthBadgeLayout(setting: setting, plates: plates, loaded: loaded, size: size)
        // Both appearances in one asset, so the image view follows dark mode itself.
        let asset = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let format = UIGraphicsImageRendererFormat.preferred()
            // A cell configured before it joins a window reports a scale of 0.
            format.scale = scale > 0 ? scale : 3
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                draw(layout, earned: earned, traits: traits, in: context.cgContext)
            }
            asset.register(image, with: traits)
        }
        let image = asset.image(with: UITraitCollection(userInterfaceStyle: .light))
        cache.setObject(image, forKey: key)
        return image
    }

    /// "2 × 45 + 25 lb per side", for VoiceOver.
    static func plateSummary(lift: String?, targetLb: Double) -> String? {
        guard StrengthBadgeSetting(lift: lift) != nil else { return nil }
        let plates = BarbellPlates.perSide(total: targetLb, unit: .pounds)
        guard !plates.isEmpty else { return nil }
        var groups: [(size: Double, count: Int)] = []
        for plate in plates {
            if groups.last?.size == plate { groups[groups.count - 1].count += 1 } else { groups.append((plate, 1)) }
        }
        let text = groups.map { $0.count > 1 ? "\($0.count) × \(FitnessRulerUnit.numberString($0.size))" : FitnessRulerUnit.numberString($0.size) }
            .joined(separator: " + ")
        return String(format: AppLanguage.text("%@ per side"), "\(text) lb")
    }

    private static func draw(_ layout: StrengthBadgeLayout, earned: Bool, traits: UITraitCollection, in context: CGContext) {
        func resolved(_ color: UIColor) -> CGColor { color.resolvedColor(with: traits).cgColor }
        let dark = traits.userInterfaceStyle == .dark
        // The setting stays quiet so the plates carry the colour.
        let ink = resolved(UIColor.label.withAlphaComponent(earned ? (dark ? 0.24 : 0.18) : 0.11))
        let grey = resolved(UIColor.label.withAlphaComponent(0.3))
        let steel = earned ? resolved(PlateArt.steel) : grey
        let collarSteel = earned ? resolved(UIColor(white: dark ? 0.58 : 0.5, alpha: 1)) : grey

        drawSetting(layout, ink: ink, in: context)

        context.setFillColor(steel)
        context.fill(layout.shaft)
        for sleeve in layout.sleeves {
            context.addPath(UIBezierPath(roundedRect: sleeve, cornerRadius: 0.6).cgPath)
            context.fillPath()
        }
        context.setFillColor(collarSteel)
        for collar in layout.collars {
            context.addPath(UIBezierPath(roundedRect: collar, cornerRadius: 0.5).cgPath)
            context.fillPath()
        }

        let lifted = resolved(UIColor.label.withAlphaComponent(dark ? 0.42 : 0.3))
        let pending = grey
        for plate in layout.plates {
            let rect = plate.rect
            let path = UIBezierPath(roundedRect: rect, cornerRadius: min(1.4, rect.width / 2.2)).cgPath
            if earned {
                context.setFillColor(resolved(PlateArt.color(rank: plate.rank, unit: .pounds)))
                context.addPath(path)
                context.fillPath()
                // A lit left edge and a shaded right edge read as a rubber rim.
                context.saveGState()
                context.addPath(path)
                context.clip()
                context.setFillColor(UIColor.white.withAlphaComponent(0.22).cgColor)
                context.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.3, height: rect.height))
                context.setFillColor(UIColor.black.withAlphaComponent(0.2).cgColor)
                context.fill(CGRect(x: rect.maxX - rect.width * 0.25, y: rect.minY, width: rect.width * 0.25, height: rect.height))
                context.restoreGState()
            } else if plate.loaded {
                context.setFillColor(lifted)
                context.addPath(path)
                context.fillPath()
            } else if rect.width < 2 {
                // Too thin for an outline to read; a faint fill stands in for one.
                context.setFillColor(resolved(UIColor.label.withAlphaComponent(0.14)))
                context.addPath(path)
                context.fillPath()
            } else {
                context.setStrokeColor(pending)
                context.setLineWidth(0.75)
                context.addPath(UIBezierPath(roundedRect: rect.insetBy(dx: 0.375, dy: 0.375),
                                             cornerRadius: min(1.2, rect.width / 2.2)).cgPath)
                context.strokePath()
            }
        }
    }

    private static func drawSetting(_ layout: StrengthBadgeLayout, ink: CGColor, in context: CGContext) {
        let w = layout.size.width, h = layout.size.height
        let margin = StrengthBadgeLayout.margin
        let line = max(1.2, w * 0.022)
        func fill(_ rect: CGRect, radius: CGFloat = 0.6) {
            context.addPath(UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath)
            context.fillPath()
        }
        func post(at x: CGFloat, from top: CGFloat) {
            fill(CGRect(x: x - line / 2, y: top, width: line, height: layout.floorY - top))
        }
        /// The cup the bar sits in, just under it on the post.
        func hook(at x: CGFloat, outward: CGFloat) {
            let y = layout.shaft.maxY
            fill(CGRect(x: min(x, x + outward), y: y, width: abs(outward), height: max(1, h * 0.035)), radius: 0.4)
        }
        context.setFillColor(ink)

        switch layout.setting {
        case .floor:
            // A platform, a touch wider in the middle where the lifter stands.
            fill(CGRect(x: margin, y: layout.floorY, width: w - 2 * margin, height: h - margin - layout.floorY), radius: 0.8)
            fill(CGRect(x: w * 0.3, y: layout.floorY - 0.6, width: w * 0.4, height: 0.6), radius: 0.3)
        case .bench:
            fill(CGRect(x: margin, y: layout.floorY - 0.8, width: w - 2 * margin, height: 0.8), radius: 0.4)
            let posts = [w / 2 - w * 0.13, w / 2 + w * 0.13]
            for x in posts {
                post(at: x, from: layout.barY - h * 0.1)
                hook(at: x, outward: (x < w / 2 ? -1 : 1) * w * 0.035)
            }
            // The bench seen end-on: pad, upright and foot.
            let pad = CGRect(x: w / 2 - w * 0.1, y: h * 0.7, width: w * 0.2, height: max(2.4, h * 0.085))
            fill(pad, radius: pad.height / 2.5)
            fill(CGRect(x: w / 2 - line / 2, y: pad.maxY, width: line, height: layout.floorY - pad.maxY))
            fill(CGRect(x: w / 2 - w * 0.08, y: layout.floorY - line, width: w * 0.16, height: line), radius: 0.5)
        case .squatRack:
            fill(CGRect(x: margin, y: layout.floorY - 0.8, width: w - 2 * margin, height: 0.8), radius: 0.4)
            let left = w / 2 - w * 0.15, right = w / 2 + w * 0.15
            for x in [left, right] {
                post(at: x, from: margin)
                hook(at: x, outward: (x < w / 2 ? 1 : -1) * w * 0.035)
            }
            // A closed frame: top crossmember and base.
            fill(CGRect(x: left - line / 2, y: margin, width: right - left + line, height: line))
            fill(CGRect(x: left - line / 2, y: layout.floorY - line, width: right - left + line, height: line))
        case .pressRack:
            fill(CGRect(x: margin, y: layout.floorY - 0.8, width: w - 2 * margin, height: 0.8), radius: 0.4)
            for x in [w / 2 - w * 0.15, w / 2 + w * 0.15] {
                post(at: x, from: layout.barY - h * 0.16)
                hook(at: x, outward: (x < w / 2 ? 1 : -1) * w * 0.035)
                fill(CGRect(x: x - w * 0.05, y: layout.floorY - line, width: w * 0.1, height: line), radius: 0.5)
            }
        }
    }
}
