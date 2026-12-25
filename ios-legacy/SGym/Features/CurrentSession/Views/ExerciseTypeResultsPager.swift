import SwiftUI
import UIKit

/// Native horizontal paging inside the session's vertical exercise listing.
/// Uses a UIKit UIScrollView to coordinate horizontal gestures without scroll contention,
/// with automatic adjacent page pre-rendering and predictable swipe settling.
struct ExerciseTypeResultsPager<Scope: Hashable, Page: View>: View {
    @Binding var selection: Scope
    let progress: ExercisePageProgress
    let scopes: [Scope]
    @ViewBuilder let page: (Scope) -> Page

    @State private var pageHeights: [Scope: CGFloat] = [:]

    private var selectedHeight: CGFloat {
        max(pageHeights[selection] ?? 300, 80)
    }

    var body: some View {
        ExerciseTypePagerRepresentable(
            selection: $selection,
            progress: progress,
            scopes: scopes,
            pageHeights: $pageHeights,
            page: page
        )
        .frame(height: selectedHeight, alignment: .top)
        .clipped()
    }
}

private struct ExerciseTypePagerRepresentable<Scope: Hashable, Page: View>: UIViewRepresentable {
    @Binding var selection: Scope
    let progress: ExercisePageProgress
    let scopes: [Scope]
    @Binding var pageHeights: [Scope: CGFloat]
    @ViewBuilder let page: (Scope) -> Page

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> ExerciseTypePagerScrollView {
        let scrollView = ExerciseTypePagerScrollView()
        scrollView.delegate = context.coordinator
        context.coordinator.scrollView = scrollView
        scrollView.onLayout = { [weak coordinator = context.coordinator] in
            coordinator?.handleScrollViewLayout()
        }
        return scrollView
    }

    func updateUIView(_ scrollView: ExerciseTypePagerScrollView, context: Context) {
        context.coordinator.update(representable: self)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var representable: ExerciseTypePagerRepresentable
        weak var scrollView: ExerciseTypePagerScrollView?
        private var hostingControllers: [Scope: UIHostingController<AnyView>] = [:]
        private var lastScopes: [Scope] = []
        private var lastWidth: CGFloat = 0

        init(_ representable: ExerciseTypePagerRepresentable) {
            self.representable = representable
            self.lastScopes = representable.scopes
        }

        func update(representable: ExerciseTypePagerRepresentable) {
            self.representable = representable
            guard let scrollView else { return }

            let scopesChanged = lastScopes != representable.scopes
            lastScopes = representable.scopes

            layoutContent(scopesChanged: scopesChanged)

            // If not tracking or decelerating, synchronize offset to selection
            if !scrollView.isTracking && !scrollView.isDecelerating {
                syncOffsetToSelection(animated: false)
            }
        }

        func handleScrollViewLayout() {
            guard let scrollView else { return }
            let width = scrollView.bounds.width
            guard width > 0 else { return }

            if abs(width - lastWidth) > 0.5 {
                lastWidth = width
                layoutContent(scopesChanged: false)
                syncOffsetToSelection(animated: false)
            }
        }

        private func syncOffsetToSelection(animated: Bool) {
            guard let scrollView else { return }
            let width = scrollView.bounds.width
            guard width > 0 else { return }

            if let targetIndex = representable.scopes.firstIndex(of: representable.selection) {
                let targetX = CGFloat(targetIndex) * width
                if abs(scrollView.contentOffset.x - targetX) > 1 {
                    scrollView.setContentOffset(CGPoint(x: targetX, y: 0), animated: animated)
                    representable.progress.position = CGFloat(targetIndex)
                }
            }
        }

        func layoutContent(scopesChanged: Bool) {
            guard let scrollView else { return }
            let width = scrollView.bounds.width
            guard width > 0, !representable.scopes.isEmpty else { return }

            let totalWidth = width * CGFloat(representable.scopes.count)
            if scrollView.contentSize.width != totalWidth || scrollView.contentSize.height != scrollView.bounds.height {
                scrollView.contentSize = CGSize(width: totalWidth, height: scrollView.bounds.height)
            }

            guard let selectedIndex = representable.scopes.firstIndex(of: representable.selection) else { return }

            let validIndices = Set((selectedIndex - 1)...(selectedIndex + 1))
            var keepScopes = Set<Scope>()
            for i in validIndices where i >= 0 && i < representable.scopes.count {
                keepScopes.insert(representable.scopes[i])
            }

            // Remove offscreen controllers
            for (scope, controller) in hostingControllers {
                if !keepScopes.contains(scope) || scopesChanged {
                    controller.willMove(toParent: nil)
                    controller.view.removeFromSuperview()
                    controller.removeFromParent()
                    hostingControllers.removeValue(forKey: scope)
                }
            }

            let parentVC = scrollView.parentViewController

            // Mount or update adjacent pages
            for i in validIndices where i >= 0 && i < representable.scopes.count {
                let scope = representable.scopes[i]
                let pageFrame = CGRect(
                    x: CGFloat(i) * width,
                    y: 0,
                    width: width,
                    height: max(representable.pageHeights[scope] ?? 300, 80)
                )

                let wrappedPage = AnyView(
                    representable.page(scope)
                        .fixedSize(horizontal: false, vertical: true)
                        // Card rows inside a page disable their own clipping, so
                        // keep each page's cards out of its neighbours while swiping.
                        .clipShape(HorizontalPageClip())
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] height in
                            guard let self else { return }
                            let clamped = max(height, 80)
                            if self.representable.pageHeights[scope] != clamped {
                                self.representable.pageHeights[scope] = clamped
                                if let hc = self.hostingControllers[scope] {
                                    hc.view.frame.size.height = clamped
                                }
                            }
                        }
                )

                if let existing = hostingControllers[scope] {
                    existing.rootView = wrappedPage
                    if existing.view.frame != pageFrame {
                        existing.view.frame = pageFrame
                    }
                    if existing.parent == nil, let parentVC {
                        parentVC.addChild(existing)
                        existing.didMove(toParent: parentVC)
                    }
                } else {
                    let hc = UIHostingController(rootView: wrappedPage)
                    hc.view.backgroundColor = .clear
                    hc.view.frame = pageFrame
                    if #available(iOS 16.4, *) {
                        hc.safeAreaRegions = []
                    }
                    if let parentVC {
                        parentVC.addChild(hc)
                    }
                    scrollView.addSubview(hc.view)
                    if let parentVC {
                        hc.didMove(toParent: parentVC)
                    }
                    hostingControllers[scope] = hc

                    // Calculate initial synchronous fitting height if not known
                    if representable.pageHeights[scope] == nil {
                        let fit = hc.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
                        if fit.height > 80 {
                            let clamped = max(fit.height, 80)
                            representable.pageHeights[scope] = clamped
                            hc.view.frame.size.height = clamped
                        }
                    }
                }
            }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            let width = scrollView.bounds.width
            guard width > 0, !representable.scopes.isEmpty else { return }

            let pos = scrollView.contentOffset.x / width
            let clamped = min(max(pos, 0), CGFloat(representable.scopes.count - 1))
            representable.progress.position = clamped
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate {
                settle()
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            settle()
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            settle()
        }

        private func settle() {
            guard let scrollView else { return }
            let width = scrollView.bounds.width
            guard width > 0, !representable.scopes.isEmpty else { return }

            let index = min(max(Int((scrollView.contentOffset.x / width).rounded()), 0), representable.scopes.count - 1)
            let settledScope = representable.scopes[index]
            if representable.selection != settledScope {
                representable.selection = settledScope
            }
            representable.progress.position = CGFloat(index)
            layoutContent(scopesChanged: false)
        }
    }
}

/// Clips only the left and right edges, so card shadows can still spill
/// above and below the page.
private struct HorizontalPageClip: Shape {
    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: 0, dy: -200))
    }
}

final class ExerciseTypePagerScrollView: UIScrollView, UIGestureRecognizerDelegate {
    var onLayout: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isPagingEnabled = true
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bounces = true
        alwaysBounceHorizontal = false
        alwaysBounceVertical = false
        clipsToBounds = true
        contentInset = .zero
        contentInsetAdjustmentBehavior = .never
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer == panGestureRecognizer {
            let velocity = panGestureRecognizer.velocity(in: self)
            if abs(velocity.y) > abs(velocity.x) {
                return false
            }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}

private extension UIView {
    var parentViewController: UIViewController? {
        var parentResponder: UIResponder? = self
        while let responder = parentResponder {
            if let vc = responder as? UIViewController {
                return vc
            }
            parentResponder = responder.next
        }
        return nil
    }
}
