// Reused from ios/FastGym/FilterReveal.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// Presentation-only motion leaves layout and hit testing immediately ready.
/// The same keyed animation replaces an interrupted reveal on rapid selection.
enum FWFilterReveal {
    static func animate(_ layer: CALayer, index: Int, reduceMotion: Bool,
                        offset: CGFloat = 6, duration: TimeInterval = 0.18) {
        let duration = reduceMotion ? 0.12 : duration
        let key = "filterReveal"
        let interrupted = layer.animation(forKey: key) != nil
        let presentation = layer.presentation()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = interrupted ? presentation?.opacity ?? 1 : 0.25
        fade.toValue = 1
        fade.duration = duration
        var animations: [CAAnimation] = [fade]
        if !reduceMotion {
            let lift = CABasicAnimation(keyPath: "transform.translation.y")
            lift.fromValue = interrupted ? presentation?.value(forKeyPath: "transform.translation.y") ?? 0 : offset
            lift.toValue = 0
            lift.duration = duration
            animations.append(lift)
        }
        let reveal = CAAnimationGroup()
        reveal.animations = animations
        reveal.duration = duration
        reveal.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + (reduceMotion ? 0 : Double(min(index, 4)) * 0.03)
        reveal.fillMode = .backwards
        reveal.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        layer.add(reveal, forKey: key)
    }
}
