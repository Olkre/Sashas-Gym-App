import Combine
import SwiftUI
import UIKit

/// FastGym's native paging and controller reuse, with SGym's existing editors.
/// Card identities, rather than positions/count, own each editor's local state.
struct SessionExercisePager<ID: Hashable, Page: View>: UIViewControllerRepresentable {
    var pageIDs: [ID]
    @Binding var selectedIndex: Int
    var onScrollingPageChange: (Int?) -> Void = { _ in }
    @ViewBuilder var page: (_ index: Int, _ effectsEnabled: Bool) -> Page

    func makeUIViewController(context: Context) -> SessionExercisePagerController<ID, Page> {
        let controller = SessionExercisePagerController<ID, Page>()
        updateUIViewController(controller, context: context)
        return controller
    }

    func updateUIViewController(_ controller: SessionExercisePagerController<ID, Page>, context: Context) {
        controller.update(self, environment: context.environment)
    }

    static func dismantleUIViewController(_ controller: SessionExercisePagerController<ID, Page>, coordinator: ()) {
        controller.stop()
    }
}

private final class SessionExercisePageActivity: ObservableObject {
    @Published var effectsEnabled = false
}

private struct SessionExerciseHostedPage<Page: View>: View {
    @ObservedObject var activity: SessionExercisePageActivity
    var environment: EnvironmentValues
    var page: (Bool) -> Page

    var body: some View {
        page(activity.effectsEnabled)
            .environment(\.self, environment)
    }
}

final class SessionExercisePagerController<ID: Hashable, Page: View>: UIPageViewController,
    UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    private typealias Host = UIHostingController<SessionExerciseHostedPage<Page>>
    private struct PreparedPage {
        let controller: Host
        let activity: SessionExercisePageActivity
        var preparedSize: CGSize = .zero
    }

    private var source: SessionExercisePager<ID, Page>?
    private var environment = EnvironmentValues()
    private var ids: [ID] = []
    private var prepared: [ID: PreparedPage] = [:]
    private var displayedID: ID?
    private var transitionStartIndex: Int?
    private var requestedIndex = 0
    private var reportedScrollingPage: Int?
    private var pagingObservation: NSKeyValueObservation?
    private let emptyPage = UIViewController()

    init() {
        super.init(transitionStyle: .scroll, navigationOrientation: .horizontal)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        dataSource = self
        delegate = self
        // Only the page controller's own scroll view, never an editor's scroll.
        guard let scroll = view.subviews.compactMap({ $0 as? UIScrollView }).first else { return }
        scroll.isDirectionalLockEnabled = true
        pagingObservation = scroll.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
            MainActor.assumeIsolated {
                guard let self, let start = self.transitionStartIndex, scroll.bounds.width > 0 else { return }
                // UIPageViewController keeps its selected page in the center slot.
                let progress = (scroll.contentOffset.x - scroll.bounds.width) / scroll.bounds.width
                self.reportScrollingPage(self.clamped(start + Int(progress.rounded())))
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Preserve the enclosing navigation controller's back gesture.
        if let pop = navigationController?.interactivePopGestureRecognizer,
           let scroll = view.subviews.compactMap({ $0 as? UIScrollView }).first {
            scroll.panGestureRecognizer.require(toFail: pop)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard transitionStartIndex == nil, let displayedID,
              let index = ids.firstIndex(of: displayedID) else { return }
        prepareNeighbors(around: index)
    }

    func update(_ source: SessionExercisePager<ID, Page>, environment: EnvironmentValues) {
        let changedIDs = ids != source.pageIDs
        self.source = source
        self.environment = environment
        ids = source.pageIDs
        requestedIndex = clamped(source.selectedIndex)
        loadViewIfNeeded()
        view.subviews.compactMap { $0 as? UIScrollView }.first?.isScrollEnabled = ids.count > 1

        if changedIDs {
            // Clear UIKit's neighbor cache after additions, deletions or reorder.
            dataSource = nil
            transitionStartIndex = nil
            reportScrollingPage(nil, deferred: true)
            prepared = prepared.filter { ids.contains($0.key) }
            dataSource = self
        }

        // Refresh inputs/closures without replacing controllers or editor state.
        for (id, page) in prepared {
            guard let index = ids.firstIndex(of: id) else { continue }
            page.controller.rootView = root(index: index, activity: page.activity)
        }

        if transitionStartIndex == nil {
            show(requestedIndex)
        }
        if source.selectedIndex != requestedIndex {
            let binding = source.$selectedIndex
            let expected = source.selectedIndex
            let corrected = requestedIndex
            let expectedIDs = ids
            // Never publish a SwiftUI binding from updateUIViewController.
            DispatchQueue.main.async { [weak self] in
                guard self?.ids == expectedIDs, binding.wrappedValue == expected else { return }
                binding.wrappedValue = corrected
            }
        }
    }

    func stop() {
        pagingObservation = nil
        delegate = nil
        dataSource = nil
        displayedID = nil
        transitionStartIndex = nil
        ids.removeAll()
        source = nil
        prepared.removeAll()
    }

    private func clamped(_ index: Int) -> Int {
        min(max(index, 0), max(ids.count - 1, 0))
    }

    private func root(index: Int, activity: SessionExercisePageActivity) -> SessionExerciseHostedPage<Page> {
        let factory = source!.page
        return SessionExerciseHostedPage(activity: activity, environment: environment) { effects in
            factory(index, effects)
        }
    }

    private func controller(at index: Int) -> Host? {
        guard ids.indices.contains(index) else { return nil }
        let id = ids[index]
        if let page = prepared[id] { return page.controller }
        let activity = SessionExercisePageActivity()
        let controller = Host(rootView: root(index: index, activity: activity))
        controller.view.backgroundColor = .clear
        // The editor already receives SGym's explicit safe-area insets.
        controller.safeAreaRegions = []
        prepared[id] = PreparedPage(controller: controller, activity: activity)
        return controller
    }

    private func show(_ index: Int) {
        guard let destination = controller(at: index) else {
            displayedID = nil
            // UIKit requires exactly one controller even when the workout has
            // no exercises. Release all editor hosts in favor of an empty page.
            setViewControllers([emptyPage], direction: .forward, animated: false)
            prepared.removeAll()
            return
        }
        let id = ids[index]
        if displayedID != id || viewControllers?.first !== destination {
            view.endEditing(true)
            let oldIndex = displayedID.flatMap { ids.firstIndex(of: $0) } ?? index
            displayedID = id
            // Like FastGym's dot scrubbing, jumps are immediate and never queue
            // transitions while the user is selecting another destination.
            dataSource = nil
            setViewControllers([destination], direction: index >= oldIndex ? .forward : .reverse, animated: false)
            dataSource = self
        }
        prepareNeighbors(around: index)
        updateEffects()
    }

    private func prepareNeighbors(around index: Int) {
        let window = max(index - 1, 0)...min(index + 1, ids.count - 1)
        for neighbor in window {
            guard let controller = controller(at: neighbor) else { continue }
            let id = ids[neighbor]
            guard view.bounds.width > 0, view.bounds.height > 0,
                  prepared[id]?.preparedSize != view.bounds.size else { continue }
            prepared[id]?.preparedSize = view.bounds.size
            controller.loadViewIfNeeded()
            // Loading a hosting controller alone doesn't lay out its SwiftUI
            // editor. Warm that layout before UIKit asks for the next page.
            controller.view.frame = view.bounds
            _ = controller.sizeThatFits(in: view.bounds.size)
            controller.view.layoutIfNeeded()
        }
        let retained = Set(window.map { ids[$0] })
        prepared = prepared.filter { retained.contains($0.key) }
    }

    private func updateEffects() {
        for (id, page) in prepared {
            let enabled = id == displayedID && transitionStartIndex == nil
            if page.activity.effectsEnabled != enabled { page.activity.effectsEnabled = enabled }
        }
    }

    private func reportScrollingPage(_ index: Int?, deferred: Bool = false) {
        guard reportedScrollingPage != index else { return }
        reportedScrollingPage = index
        if deferred {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.reportedScrollingPage == index else { return }
                self.source?.onScrollingPageChange(index)
            }
        } else {
            source?.onScrollingPageChange(index)
        }
    }

    private func neighbor(of controller: UIViewController, offset: Int) -> UIViewController? {
        guard let id = prepared.first(where: { $0.value.controller === controller })?.key,
              let index = ids.firstIndex(of: id) else { return nil }
        return self.controller(at: index + offset)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerBefore viewController: UIViewController) -> UIViewController? {
        neighbor(of: viewController, offset: -1)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerAfter viewController: UIViewController) -> UIViewController? {
        neighbor(of: viewController, offset: 1)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            willTransitionTo pendingViewControllers: [UIViewController]) {
        guard let displayedID, let index = ids.firstIndex(of: displayedID) else { return }
        transitionStartIndex = index
        requestedIndex = index
        updateEffects()
        reportScrollingPage(index)
    }

    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        guard let start = transitionStartIndex else { return }
        transitionStartIndex = nil
        let visible = viewControllers?.first
        let id = prepared.first { $0.value.controller === visible }?.key
        let settled = id.flatMap { ids.firstIndex(of: $0) } ?? clamped(start)
        displayedID = id
        // A dot selection made during a drag wins after UIKit has settled.
        let target = requestedIndex != start ? requestedIndex : settled
        show(clamped(target))
        reportScrollingPage(nil)
        if source?.selectedIndex != clamped(target) {
            if completed { UISelectionFeedbackGenerator().selectionChanged() }
            source?.selectedIndex = clamped(target)
        }
    }
}
