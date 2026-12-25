// Reused from ios/FastGym/ExercisePagerViewController.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

final class FWExercisePagerViewController: UIPageViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private let store: NativeWorkoutAdapter
    private let startingId: String
    private var pages: [String: FWExerciseLogViewController] = [:]
    private var pageContent: [String: String] = [:]
    private var observer: UUID?
    private let pageDots = FWExercisePageDots()
    private let breakButton = FWBreakTimerButton()
    private let closeButton: UIButton = {
        // Let UIKit own the interactive glass response, without an additional
        // scale/opacity animation from FWPressableControl.
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .gray()
        }
        configuration.image = UIImage(systemName: "xmark")
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        configuration.baseForegroundColor = .label
        configuration.cornerStyle = .capsule
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = "Close"
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 44),
            button.heightAnchor.constraint(equalToConstant: 44),
        ])
        return button
    }()
    private var pagingObservation: NSKeyValueObservation?

    init(store: NativeWorkoutAdapter, sessionExerciseId: String) {
        self.store = store
        self.startingId = sessionExerciseId
        super.init(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal,
            options: [UIPageViewController.OptionsKey.interPageSpacing: 20]
        )
    }

    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        if let observer { store.stopObserving(observer) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        dataSource = self
        delegate = self
        view.backgroundColor = FWTheme.exerciseBackground
        navigationItem.largeTitleDisplayMode = .never
        configurePageControl()
        configureTopControls()
        let exercise = store.session?.exercises.first { $0.id == startingId } ?? store.session?.exercises.first
        if let exercise {
            let page = page(for: exercise)
            setViewControllers([page], direction: .forward, animated: false)
            updatePageIndicator(for: page)
            preload(around: page)
        }
        observer = store.observe { [weak self] in self?.sync() }
        observePaging()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // SGym's page has no bar: the name heads the content and the
        // controls float top-right.
        navigationController?.setNavigationBarHidden(true, animated: animated)
        // Scrolling must never dismiss the sheet; close with X or a deliberate pull.
        navigationController?.isModalInPresentation = isSheetRoot
        if isSheetRoot { navigationController?.presentationController?.delegate = self }
    }

    /// The sheet refuses to slide away mid-scroll; a full pull down from the
    /// top of the page still closes it.
    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        close()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if !isSheetRoot { navigationController?.setNavigationBarHidden(false, animated: animated) }
    }

    /// SGym's `CurrentSessionDetailPage` overlay: break timer, then a glass X.
    private func configureTopControls() {
        breakButton.store = store
        closeButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            self.close()
        }, for: .touchUpInside)
        let controls = UIStackView(arrangedSubviews: [breakButton, closeButton])
        controls.axis = .horizontal
        controls.alignment = .center
        controls.spacing = 18
        controls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            controls.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -15),
        ])
    }

    /// Opened as the root of its own sheet, rather than pushed onto the workout.
    private var isSheetRoot: Bool {
        navigationController?.viewControllers.first === self && navigationController?.presentingViewController != nil
    }

    func close() {
        view.endEditing(true)
        if isSheetRoot {
            dismiss(animated: true)
        } else {
            navigationController?.popViewController(animated: true)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Only a pushed pager has a back swipe to defer to.
        guard !isSheetRoot, let pop = navigationController?.interactivePopGestureRecognizer else { return }
        pagingScrollView?.panGestureRecognizer.require(toFail: pop)
        for case let pan as UIPanGestureRecognizer in gestureRecognizers {
            pan.require(toFail: pop)
        }
    }

    func attach(contentScroll: UIScrollView) {
        // The paging and page scroll views already split drags by direction.
        // Making the page wait for the pager let the sheet's own drag win
        // and close it while scrolling.
        pagingScrollView?.isDirectionalLockEnabled = true
    }

    private var pagingScrollView: UIScrollView? {
        func find(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView { return scroll }
            for subview in view.subviews {
                if let found = find(subview) { return found }
            }
            return nil
        }
        return find(view)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        neighbor(of: viewController, offset: -1)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        neighbor(of: viewController, offset: 1)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool
    ) {
        guard completed, let page = viewControllers?.first as? FWExerciseLogViewController else { return }
        updatePageIndicator(for: page)
        view.endEditing(true)
        preload(around: page)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    private func preload(around viewController: UIViewController) {
        for offset in [-1, 1] {
            (neighbor(of: viewController, offset: offset) as? FWExerciseLogViewController)?.loadViewIfNeeded()
        }
    }

    private func neighbor(of viewController: UIViewController, offset: Int) -> UIViewController? {
        guard let current = viewController as? FWExerciseLogViewController,
              let exercises = store.session?.exercises,
              let index = exercises.firstIndex(where: { $0.id == current.sessionExerciseId })
        else { return nil }
        let next = index + offset
        guard exercises.indices.contains(next) else { return nil }
        return page(for: exercises[next])
    }

    private func page(for exercise: FWSessionExercise) -> FWExerciseLogViewController {
        let icon = store.catalog.first { $0.id == exercise.exerciseId }?.icon ?? ""
        let signature = "\(exercise.name)|\(exercise.exerciseType)|\(icon)"
        if let existing = pages[exercise.id], pageContent[exercise.id] == signature { return existing }
        pageContent[exercise.id] = signature
        let controller = FWExerciseLogViewController(
            store: store,
            exerciseId: exercise.exerciseId,
            sessionExerciseId: exercise.id,
            name: exercise.name,
            exerciseType: exercise.exerciseType
        )
        controller.additionalSafeAreaInsets.bottom = 48
        controller.onOpenExercise = { [weak self] id in self?.show(sessionExerciseId: id) }
        pages[exercise.id] = controller
        return controller
    }

    private func configurePageControl() {
        pageDots.translatesAutoresizingMaskIntoConstraints = false
        pageDots.onSelect = { [weak self] index, animated in self?.show(index: index, animated: animated) }
        view.addSubview(pageDots)
        NSLayoutConstraint.activate([
            pageDots.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pageDots.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -1),
        ])
    }

    /// Moves the active dot while a swipe is still in flight, like the main app.
    private func observePaging() {
        guard let paging = pagingScrollView else { return }
        pagingObservation = paging.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
            MainActor.assumeIsolated {
                guard let self, scroll.isTracking || scroll.isDecelerating, scroll.bounds.width > 0 else { return }
                // The paging scroll view keeps the current page in the middle slot.
                let progress = (scroll.contentOffset.x - scroll.bounds.width) / scroll.bounds.width
                self.pageDots.setHighlighted(self.pageDots.selectedIndex + Int(progress.rounded()))
            }
        }
    }

    private func show(index: Int, animated: Bool) {
        guard let exercises = store.session?.exercises,
              exercises.indices.contains(index),
              let current = viewControllers?.first as? FWExerciseLogViewController else { return }
        let target = exercises[index]
        guard target.id != current.sessionExerciseId else { return }
        let currentIndex = exercises.firstIndex { $0.id == current.sessionExerciseId } ?? index
        let direction: UIPageViewController.NavigationDirection = index > currentIndex ? .forward : .reverse
        let destination = page(for: target)
        // Scrubbing jumps without animation so rapid changes never queue page transitions.
        let animate = animated && !UIAccessibility.isReduceMotionEnabled
        setViewControllers([destination], direction: direction, animated: animate)
        title = destination.title
        destination.loadViewIfNeeded()
        preload(around: destination)
        view.endEditing(true)
    }

    private func show(sessionExerciseId: String) {
        guard let index = store.session?.exercises.firstIndex(where: { $0.id == sessionExerciseId }) else { return }
        show(index: index, animated: true)
        if let page = viewControllers?.first as? FWExerciseLogViewController { updatePageIndicator(for: page) }
    }

    private func updatePageIndicator(for page: FWExerciseLogViewController) {
        guard let exercises = store.session?.exercises,
              let index = exercises.firstIndex(where: { $0.id == page.sessionExerciseId }) else { return }
        pageDots.titles = exercises.map(\.name)
        pageDots.setSelected(index)
        pageDots.isHidden = exercises.count < 2
    }

    private func sync() {
        guard let exercises = store.session?.exercises else { return }
        let ids = Set(exercises.map(\.id))
        guard let visible = viewControllers?.first as? FWExerciseLogViewController else { return }
        guard ids.contains(visible.sessionExerciseId) else {
            // The visible exercise was removed: show its neighbor, or close.
            pages[visible.sessionExerciseId] = nil
            guard let next = exercises.first(where: { pages[$0.id] != nil }) ?? exercises.first else {
                close()
                return
            }
            let page = page(for: next)
            setViewControllers([page], direction: .reverse, animated: !UIAccessibility.isReduceMotionEnabled)
            updatePageIndicator(for: page)
            preload(around: page)
            return
        }
        if let current = exercises.first(where: { $0.id == visible.sessionExerciseId }) {
            let refreshed = page(for: current)
            if refreshed !== visible { setViewControllers([refreshed], direction: .forward, animated: false); preload(around: refreshed) }
            updatePageIndicator(for: refreshed)
        }
    }
}
