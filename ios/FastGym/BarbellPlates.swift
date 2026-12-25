import UIKit

/// Weight-to-plates maths for drawings of a loaded bar (badges, celebrations).
/// Uses the plate calculator's sizes and heaviest-first fill, so a weight breaks
/// down the same way as `PlateLoad` does in the plate calculator.
enum BarbellPlates {
    static func sizes(for unit: WeightUnit) -> [Double] {
        unit == .pounds ? [45, 35, 25, 10, 5, 2.5, 1.25] : [25, 20, 15, 10, 5, 2.5, 1.25]
    }

    static func standardBar(for unit: WeightUnit) -> Double { unit == .pounds ? 45 : 20 }

    /// Plates for one side, heaviest (innermost) first: 135 → [45], 185 → [45, 25],
    /// 315 → [45, 45, 45]. Weight the plates can't make exactly is left off.
    static func perSide(total: Double, bar: Double, sizes: [Double]) -> [Double] {
        guard total.isFinite, bar.isFinite else { return [] }
        var remaining = max(0, (total - bar) / 2)
        var plates: [Double] = []
        for size in sizes.sorted(by: >) where size > 0 {
            while remaining + 1e-6 >= size {
                plates.append(size)
                remaining -= size
            }
        }
        return plates
    }

    static func perSide(total: Double, unit: WeightUnit) -> [Double] {
        perSide(total: total, bar: standardBar(for: unit), sizes: sizes(for: unit))
    }

    /// How many of `plates` (innermost first) are on the bar once the lifter has
    /// reached `reached`: toward 315 ([45, 45, 45]), a best of 280 loads two.
    static func loadedCount(_ plates: [Double], bar: Double, reached: Double) -> Int {
        guard reached.isFinite else { return 0 }
        var total = bar
        var count = 0
        for plate in plates {
            total += 2 * plate
            guard total <= reached + 1e-6 else { break }
            count += 1
        }
        return count
    }
}

/// The plate calculator's plate colours and proportions, for flat drawings.
enum PlateArt {
    /// Position in `BarbellPlates.sizes(for:)`; unknown sizes draw as the smallest plate.
    static func rank(_ size: Double, unit: WeightUnit) -> Int {
        let sizes = BarbellPlates.sizes(for: unit)
        return sizes.firstIndex(of: size) ?? sizes.count - 1
    }

    /// Competition colours (45 lb blue, 35 yellow, 25 green, 10 red, 5 black,
    /// 2.5 and 1.25 steel; kilogram plates start at red 25 kg).
    static func color(rank: Int, unit: WeightUnit) -> UIColor {
        let blue = UIColor(red: 0.09, green: 0.25, blue: 0.55, alpha: 1)
        let yellow = UIColor(red: 0.9, green: 0.67, blue: 0.18, alpha: 1)
        let green = UIColor(red: 0.1, green: 0.4, blue: 0.27, alpha: 1)
        let red = UIColor(red: 0.68, green: 0.13, blue: 0.15, alpha: 1)
        let large = unit == .pounds ? [blue, yellow, green, red] : [red, blue, yellow, green]
        if rank < 4 { return large[max(0, rank)] }
        return rank == 4 ? UIColor(red: 0.2, green: 0.205, blue: 0.225, alpha: 1) : steel
    }

    static let steel = UIColor(red: 0.71, green: 0.725, blue: 0.75, alpha: 1)

    /// Diameter relative to a full-size bumper.
    static func height(rank: Int) -> CGFloat { heights[min(max(0, rank), heights.count - 1)] }
    /// Thickness relative to the thickest plate.
    static func thickness(rank: Int) -> CGFloat { thicknesses[min(max(0, rank), thicknesses.count - 1)] }

    private static let heights: [CGFloat] = [1, 1, 1, 0.8, 0.64, 0.5, 0.43]
    private static let thicknesses: [CGFloat] = [1, 0.86, 0.72, 0.56, 0.42, 0.26, 0.22]
}
