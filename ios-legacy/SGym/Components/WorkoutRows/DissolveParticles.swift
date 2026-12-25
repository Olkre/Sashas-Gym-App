import SwiftUI

struct DissolveParticles: View {
    @State private var isExpanded = false

    private let particles: [DissolveParticle] = [
        .init(x: -0.42, y: -0.30, dx: 72, dy: -10, size: 4, delay: 0.00),
        .init(x: -0.30, y: 0.02, dx: 66, dy: 8, size: 5, delay: 0.02),
        .init(x: -0.18, y: 0.30, dx: 58, dy: 14, size: 3, delay: 0.04),
        .init(x: -0.05, y: -0.18, dx: 52, dy: -16, size: 4, delay: 0.05),
        .init(x: 0.08, y: 0.20, dx: 46, dy: 12, size: 5, delay: 0.01),
        .init(x: 0.20, y: -0.34, dx: 40, dy: -14, size: 3, delay: 0.04),
        .init(x: 0.32, y: 0.00, dx: 34, dy: -3, size: 4, delay: 0.06),
        .init(x: 0.43, y: 0.26, dx: 28, dy: 9, size: 5, delay: 0.02),
        .init(x: -0.36, y: 0.22, dx: 70, dy: 12, size: 3, delay: 0.08),
        .init(x: -0.02, y: -0.02, dx: 50, dy: -4, size: 6, delay: 0.00),
        .init(x: 0.26, y: -0.16, dx: 36, dy: -9, size: 4, delay: 0.07),
        .init(x: 0.40, y: -0.28, dx: 30, dy: -12, size: 3, delay: 0.05)
    ]

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ForEach(particles) { particle in
                    Circle()
                        .fill(Color(.systemGray3))
                        .frame(width: particle.size, height: particle.size)
                        .position(
                            x: proxy.size.width * (0.5 + particle.x),
                            y: proxy.size.height * (0.5 + particle.y)
                        )
                        .offset(
                            x: isExpanded ? particle.dx : 0,
                            y: isExpanded ? particle.dy : 0
                        )
                        .scaleEffect(isExpanded ? 0.2 : 1)
                        .opacity(isExpanded ? 0 : 0.85)
                        .animation(
                            .easeOut(duration: 0.32).delay(particle.delay),
                            value: isExpanded
                        )
                }
            }
        }
        .onAppear {
            isExpanded = true
        }
    }
}

private struct DissolveParticle: Identifiable {
    let id = UUID()
    var x: CGFloat
    var y: CGFloat
    var dx: CGFloat
    var dy: CGFloat
    var size: CGFloat
    var delay: Double
}
