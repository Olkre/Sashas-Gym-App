import SwiftUI

struct DuplicateParticles: View {
    @State private var isExpanded = false

    private let particles: [DuplicateParticle] = [
        .init(x: -0.30, y: -0.18, dx: -22, dy: -16, size: 5),
        .init(x: 0.04, y: -0.25, dx: 2, dy: -24, size: 5),
        .init(x: 0.30, y: 0.14, dx: 22, dy: 17, size: 5),
        .init(x: -0.10, y: 0.24, dx: -8, dy: 23, size: 4),
    ]

    var body: some View {
        Canvas { context, size in
            let progress: CGFloat = isExpanded ? 1 : 0

            for particle in particles {
                let diameter = particle.size * (1 - 0.7 * progress)
                let origin = CGPoint(
                    x: size.width * (0.5 + particle.x) + particle.dx * progress,
                    y: size.height * (0.5 + particle.y) + particle.dy * progress
                )
                let rect = CGRect(
                    x: origin.x - diameter / 2,
                    y: origin.y - diameter / 2,
                    width: diameter,
                    height: diameter
                )
                context.opacity = 0.85 * (1 - progress)
                context.fill(Path(ellipseIn: rect), with: .color(.accentColor))
            }
        }
        .animation(.easeOut(duration: 0.24), value: isExpanded)
        .onAppear {
            isExpanded = true
        }
    }
}

private struct DuplicateParticle {
    var x: CGFloat
    var y: CGFloat
    var dx: CGFloat
    var dy: CGFloat
    var size: CGFloat
}
