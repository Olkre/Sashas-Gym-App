import SwiftUI
import UIKit
import Darwin

@main
struct ConfettiCostApp: App {
    @State private var showsConfetti = false
    @State private var cost = CostMonitor()
    var body: some Scene {
        WindowGroup {
            GeometryReader { p in
                ZStack {
                    Color.black
                    if showsConfetti { DynamicIslandConfetti(originX: p.size.width / 2, originY: 80) }
                }
            }.ignoresSafeArea()
            .task {
                try? await Task.sleep(for: .seconds(1))
                cost.start()
                showsConfetti = true
                try? await Task.sleep(for: .seconds(6))
                cost.finish()
                #if !BASELINE_CONFETTI
                let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }!
                @MainActor func findEmitter(_ view: UIView) -> ConfettiEmitterView? {
                    if let emitter = view as? ConfettiEmitterView { return emitter }
                    return view.subviews.compactMap(findEmitter).first
                }
                guard let view = findEmitter(window), let layer = view.emitter,
                      layer.emitterSize.width >= window.bounds.width * 0.8,
                      layer.birthRate == 0, !view.isUserInteractionEnabled,
                      view.accessibilityElementsHidden else {
                    print("FAIL: confetti spread, lifecycle or hit testing"); fflush(stdout); exit(1)
                }
                showsConfetti = false
                try? await Task.sleep(for: .milliseconds(100))
                guard findEmitter(window) == nil, view.emitter == nil else {
                    print("FAIL: teardown left particles running"); fflush(stdout); exit(1)
                }
                print("PASS: confetti spread, finite emission, pass-through and teardown")
                #endif
                fflush(stdout)
                exit(0)
            }
        }
    }
}
final class CostMonitor: NSObject {
    var link: CADisplayLink?
    var intervals: [Double] = []
    var last: Double = 0
    var initialCPU: Double = 0
    func cpu() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }
    func start() {
        initialCPU = cpu()
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }
    func finish() {
        link?.invalidate()
        let sorted = intervals.sorted()
        print("MEASURE cpu_seconds=\(cpu() - initialCPU) callbacks=\(sorted.count) p95_interval_ms=\(sorted[Int(Double(sorted.count - 1) * 0.95)] * 1000) intervals_over_25ms=\(sorted.filter { $0 > 0.025 }.count)")
        fflush(stdout)
    }
    @objc func tick(_ sender: CADisplayLink) {
        let now = CACurrentMediaTime()
        if last > 0 { intervals.append(now - last) }
        last = now
    }
}
