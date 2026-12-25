import SwiftUI
import UIKit
import Darwin
@main struct GlassRegression: App {
    var body: some Scene {
        WindowGroup { Text("Glass checks").onAppear { Task { @MainActor in await check() } } }
    }
    @MainActor func check() async {
        let track = GlassPillTrack(frame: CGRect(x: 0, y: 0, width: 402, height: 64))
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        let window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        window.rootViewController = controller
        controller.view.addSubview(track)
        track.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            track.centerXAnchor.constraint(equalTo: controller.view.centerXAnchor),
            track.widthAnchor.constraint(equalToConstant: 402),
            track.heightAnchor.constraint(equalToConstant: 64),
            track.bottomAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        precondition(abs(track.frame.maxY - (controller.view.bounds.height - controller.view.safeAreaInsets.bottom - 8)) < 1,
                     "The glass demo must sit above the bottom safe area")
        let tabs = MusclePillTab.demoTabs
        precondition(tabs.first?.id == "all")
        precondition(tabs[0].exercises.count == tabs.dropFirst().flatMap(\.exercises).count)
        let triceps = tabs.firstIndex { $0.id == "triceps" }!
        let absIndex = tabs.firstIndex { $0.id == "abs" }!
        track.configure(tabs: tabs.map { GlassPillItem(id: $0.id, title: $0.title, accent: $0.accent) }, position: CGFloat(triceps))
        track.layoutIfNeeded()
        precondition(track.indicator.contentView.subviews.compactMap { $0 as? UILabel }.isEmpty,
                     "Moving badge must not carry a category label")
        let fixedButtons = track.scrollView.subviews.compactMap { $0 as? UIButton }
        precondition(fixedButtons.allSatisfy { $0.configuration?.image == nil }, "Chips must not contain icons")
        precondition(track.scrollView.canCancelContentTouches && !track.scrollView.delaysContentTouches,
                     "Chips must receive taps immediately and yield to scrolling on movement")
        precondition(fixedButtons.allSatisfy { track.scrollView.touchesShouldCancel(in: $0) },
                     "A drag starting on any chip must cancel its pending selection and scroll")
        let badgePan = track.scrollView.gestureRecognizers!.compactMap { $0 as? UIPanGestureRecognizer }
            .first { $0 !== track.scrollView.panGestureRecognizer }!
        let badgeHold = track.scrollView.gestureRecognizers!.compactMap { $0 as? UILongPressGestureRecognizer }.first!
        precondition(badgeHold.minimumPressDuration >= 0.3 && badgeHold.allowableMovement <= 10,
                     "The selected chip must not grab ordinary taps or swipes")
        precondition(!track.gestureRecognizerShouldBegin(badgePan),
                     "Dragging from the selected chip must scroll before a deliberate hold")
        let fixedFrames = fixedButtons.map(\.frame)
        let selectedLabels = track.scrollView.subviews.first { $0.mask != nil }!
        let whiteLabels = selectedLabels.subviews.compactMap { $0 as? UILabel }
        let selectionMask = selectedLabels.mask!
        let animationGeometry = track.scrollView.subviews.first { $0.alpha == 0 }!
        precondition(whiteLabels.count == tabs.count && whiteLabels.allSatisfy { $0.textColor == .white },
                     "Selected text must be white in both appearances")
        precondition(whiteLabels.map(\.frame) == fixedFrames, "White labels must align with the stationary chips")
        precondition(!selectedLabels.isUserInteractionEnabled && selectedLabels.accessibilityElementsHidden,
                     "White label overlay must not intercept taps or duplicate accessibility labels")
        func checkSelectionMask(checkTransform: Bool = true) {
            precondition(selectionMask.bounds == track.indicator.bounds && selectionMask.center == track.indicator.center,
                         "White text mask must follow the capsule bounds and center")
            if checkTransform {
                precondition(selectionMask.transform == track.indicator.transform,
                             "White text mask must follow the capsule scale and lean")
            }
            precondition(selectionMask.layer.cornerRadius == track.indicator.layer.cornerRadius,
                         "White text mask must use the capsule shape")
        }
        checkSelectionMask()
        track.scrollView.setContentOffset(CGPoint(x: 480, y: 0), animated: false)
        var selected = -1
        var position: CGFloat = -1
        track.onSelect = { selected = $0 }
        track.onTrack = { position = $0 }
        let grab = track.center(for: CGFloat(triceps)).x + 17
        let spacing = track.center(for: CGFloat(absIndex)).x - track.center(for: CGFloat(triceps)).x
        track.beginTracking(at: CGPoint(x: grab, y: 32))
        precondition(track.gestureRecognizerShouldBegin(badgePan),
                     "A deliberate badge hold must retain the existing drag-to-select interaction")
        track.track(at: CGPoint(x: grab + spacing * 0.45, y: 39), velocity: 400)
        checkSelectionMask(checkTransform: false)
        precondition(whiteLabels.map(\.center) == fixedButtons.map(\.center), "Pressed labels must keep their fixed centers")
        track.track(at: CGPoint(x: grab + spacing, y: 32), velocity: 0)
        checkSelectionMask(checkTransform: false)
        precondition(abs(position - CGFloat(absIndex)) < 0.001, "Dragging a scrolled track lost the grab coordinate")
        precondition(abs(track.indicator.center.x - track.center(for: CGFloat(absIndex)).x) < 0.001)
        precondition(fixedButtons.map(\.frame) == fixedFrames, "Dragging glass moved the labels")
        track.finishTracking()
        precondition(!track.gestureRecognizerShouldBegin(badgePan) && track.scrollView.isScrollEnabled,
                     "Releasing the badge must restore ordinary chip scrolling")
        try? await Task.sleep(for: .seconds(0.6))
        precondition(selected == absIndex)
        precondition(abs(track.indicator.center.x - track.center(for: CGFloat(absIndex)).x) < 0.01)
        print("PASS: scrolled track preserves grab offset and snaps exactly to Abs")

        track.configure(tabs: MusclePillTab.demoTabs.map { GlassPillItem(id: $0.id, title: $0.title, accent: $0.accent) }, position: CGFloat(absIndex))
        track.beginTracking(at: track.center(for: CGFloat(absIndex)))
        try? await Task.sleep(for: .seconds(0.35))
        precondition(track.indicator.transform.a > 1.06 && track.indicator.transform.a < 1.12,
                     "Hold should expand glass subtly")
        track.synchronizeAnimatedSelectionMask()
        precondition(whiteLabels[absIndex].transform.a > 1.05,
                     "Selected text must expand with the held capsule")
        precondition(whiteLabels[absIndex].transform == fixedButtons[absIndex].titleLabel?.transform,
                     "White and gray title layers must scale together")
        precondition(whiteLabels[0].transform == .identity,
                     "Pressing the capsule must not enlarge unrelated titles")
        let heldScale = selectionMask.transform.a
        track.track(at: CGPoint(x: track.center(for: CGFloat(absIndex)).x - spacing * 0.7, y: 32), velocity: -400)
        precondition(abs(selectionMask.transform.a - heldScale) < 0.015,
                     "First drag frame must not jump out of the hold expansion")
        try? await Task.sleep(for: .seconds(0.25))
        precondition(track.indicator.transform.b < 0, "Glass did not lean in drag direction")
        track.finishTracking()
        try? await Task.sleep(for: .seconds(0.6))
        precondition(selected == triceps, "Expected Triceps, got \(selected); tracked \(position)")
        precondition(abs(track.indicator.center.x - track.center(for: CGFloat(triceps)).x) < 0.01)
        precondition(abs(track.indicator.transform.a - 1) < 0.01)
        precondition(whiteLabels.allSatisfy { $0.transform == .identity },
                     "Title scaling must reset after release")
        print("PASS: press scales glass, reverse drag leans left, release restores and snaps to Triceps")

        track.configure(tabs: tabs.map { GlassPillItem(id: $0.id, title: $0.title, accent: $0.accent) }, position: 0)
        track.layoutIfNeeded()
        try? await Task.sleep(for: .seconds(0.1))
        fixedButtons[1].sendActions(for: .touchUpInside)
        try? await Task.sleep(for: .seconds(0.04))
        let viewportLayer = track.scrollView.layer.presentation() ?? track.scrollView.layer
        let tappedCapsuleLayer = animationGeometry.layer.presentation()!
        let tappedMaskLayer = selectionMask.layer.presentation()!
        let tappedCapsuleCenter = viewportLayer.convert(tappedCapsuleLayer.position,
                                                       from: tappedCapsuleLayer.superlayer!).x
        let tappedMaskCenter = viewportLayer.convert(tappedMaskLayer.position,
                                                    from: tappedMaskLayer.superlayer!).x
        precondition(abs(tappedMaskCenter - tappedCapsuleCenter) < 1,
                     "Tapping a chip must move the white text mask with the capsule, not jump to the destination")
        precondition(abs(tappedMaskCenter - track.center(for: 1).x) > 8,
                     "White text must not jump to the destination while the capsule is still traveling")
        try? await Task.sleep(for: .seconds(0.6))

        // Match the real session bar and its SwiftUI updates during selection.
        track.indicatorHeight = 36
        track.configure(tabs: tabs.map { GlassPillItem(id: $0.id, title: $0.title, accent: $0.accent) }, position: 0)
        track.layoutIfNeeded()
        try? await Task.sleep(for: .seconds(0.1))
        fixedButtons[2].sendActions(for: .touchUpInside)
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(16))
            track.indicatorHeight = 36
            track.configure(tabs: tabs.map { GlassPillItem(id: $0.id, title: $0.title, accent: $0.accent) }, position: 2)
            track.setNeedsLayout()
            track.layoutIfNeeded()
            track.synchronizeAnimatedSelectionMask()
            let geometry = animationGeometry.layer.presentation()!
            precondition(abs(selectionMask.layer.presentation()!.position.x - geometry.position.x) < 1,
                         "Session updates must not delay the white mask during a tap")
            precondition(abs(selectionMask.bounds.height - 36) < 0.01,
                         "Session text mask must retain the capsule height during glass updates")
        }
        try? await Task.sleep(for: .seconds(0.6))
        fixedButtons[3].sendActions(for: .touchUpInside)
        try? await Task.sleep(for: .milliseconds(20))
        // Exercise the real app's expensive page update: the main thread can
        // be busy while the renderer continues the capsule animation.
        usleep(100_000)
        precondition(abs(selectionMask.layer.presentation()!.position.x - animationGeometry.layer.presentation()!.position.x) < 1,
                     "White text must follow the capsule while page rendering occupies the main thread")
        try? await Task.sleep(for: .seconds(0.6))
        track.indicatorHeight = 44
        track.layoutIfNeeded()

        fflush(stdout)
        track.select(9)
        try? await Task.sleep(for: .seconds(0.06))
        track.synchronizeAnimatedSelectionMask()
        let movingLayer = animationGeometry.layer.presentation()!
        let movingViewport = track.scrollView.layer.presentation() ?? track.scrollView.layer
        let liveCenter = movingViewport.convert(movingLayer.position, from: movingLayer.superlayer!).x
        let maskCenter = selectionMask.layer.presentation()!.position.x
        precondition(abs(maskCenter - liveCenter) < 1,
                     "Text mask must animate alongside the settling capsule")
        track.beginTracking(at: CGPoint(x: liveCenter + 9, y: 32))
        precondition(abs(track.indicator.center.x - liveCenter) < 8, "Interrupted spring jumped")
        track.track(at: CGPoint(x: liveCenter + 9 - 48, y: 32), velocity: -150)
        track.finishTracking(cancelled: true)
        try? await Task.sleep(for: .seconds(0.6))
        precondition(abs(track.indicator.center.x - track.center(for: CGFloat(selected)).x) < 0.01)
        print("PASS: moving glass can be grabbed and reversed without resetting to zero")
        let calves = tabs.firstIndex { $0.id == "calves" }!
        track.scrollView.setContentOffset(CGPoint(x: track.center(for: CGFloat(calves)).x - 201, y: 0), animated: false)
        let buttons = track.scrollView.subviews.compactMap { $0 as? UIButton }
        let button = buttons.first { $0.tag == calves }!
        let tapPoint = CGPoint(x: button.center.x - track.scrollView.contentOffset.x, y: 32)
        var hit = track.hitTest(tapPoint, with: nil)
        while hit != nil && !(hit is UIButton) { hit = hit?.superview }
        precondition(hit === button, "Visible chip is blocked by the indicator")
        button.sendActions(for: .touchUpInside)
        precondition(selected == calves, "Chip tap did not select its category")
        let all = buttons.first { $0.tag == 0 }!
        all.sendActions(for: .touchUpInside)
        precondition(selected == 0, "Rapid chip taps dropped the All selection")
        try? await Task.sleep(for: .seconds(0.6))
        precondition(abs(track.indicator.center.x - track.center(for: 0).x) < 0.01)
        precondition(buttons[0].bounds.width < 80 && buttons[1].frame.minX - buttons[0].frame.maxX == 6)
        print("PASS: All aggregates exercises, compact chips receive taps, and rapid taps select All")
        track.configure(tabs: tabs.map { GlassPillItem(id: $0.id, title: $0.title, accent: $0.accent) }, position: 0)
        track.beginTracking(at: track.center(for: 0))
        track.track(at: CGPoint(x: 378, y: 32), velocity: 0)
        let rightAnchor = track.indicator.center.x - track.scrollView.contentOffset.x
        let beforeRight = track.scrollView.contentOffset.x
        for _ in 0..<30 { track.advanceEdgeScrolling(by: 1.0 / 60) }
        precondition(track.scrollView.contentOffset.x > beforeRight + 40, "Right edge did not scroll")
        precondition(abs(track.indicator.center.x - track.scrollView.contentOffset.x - rightAnchor) < 0.01,
                     "Edge scrolling detached badge: anchor \(rightAnchor), actual \(track.indicator.center.x - track.scrollView.contentOffset.x), offset \(track.scrollView.contentOffset.x), position \(position)")
        track.track(at: CGPoint(x: track.scrollView.contentOffset.x + 24, y: 32), velocity: 0)
        let beforeLeft = track.scrollView.contentOffset.x
        for _ in 0..<30 { track.advanceEdgeScrolling(by: 1.0 / 60) }
        precondition(track.scrollView.contentOffset.x < beforeLeft - 30, "Left edge did not scroll")
        track.track(at: CGPoint(x: track.scrollView.contentOffset.x + 201, y: 32), velocity: 0)
        let stopped = track.scrollView.contentOffset.x
        for _ in 0..<10 { track.advanceEdgeScrolling(by: 1.0 / 60) }
        precondition(abs(track.scrollView.contentOffset.x - stopped) < 0.01, "Edge scrolling continued in center")
        track.finishTracking()
        try? await Task.sleep(for: .seconds(0.6))
        precondition(abs(track.indicator.center.x - track.center(for: CGFloat(selected)).x) < 0.01)
        let released = track.scrollView.contentOffset.x
        track.advanceEdgeScrolling(by: 1.0 / 60)
        precondition(abs(track.scrollView.contentOffset.x - released) < 0.01, "Scrolling continued after release")
        print("PASS: edge holds scroll both directions under finger, stop in center, and snap on release")
        let probe = ExercisePagingProbe()
        let host = UIHostingController(rootView: ExercisePagingHarness(probe: probe))
        window.rootViewController = host
        window.makeKeyAndVisible()
        try? await Task.sleep(for: .seconds(0.7))
        print("MEASURE: categories rendered before swiping: \(probe.renderedScopes.count)")
        fflush(stdout)
        precondition(probe.renderedScopes.count <= 3, "Pager eagerly renders every offscreen exercise category")
        func pillTrack(in view: UIView) -> GlassPillTrack? {
            if let track = view as? GlassPillTrack { return track }
            return view.subviews.lazy.compactMap { pillTrack(in: $0) }.first
        }
        let sessionTrack = pillTrack(in: host.view)!
        let sessionButtons = sessionTrack.scrollView.subviews.compactMap { $0 as? UIButton }
        // Browse the row outside the capsule, and drag the capsule to choose a
        // category. Page following must preserve both interactions.
        precondition(sessionTrack.scrollView.isScrollEnabled)
        let badgeGestures = (sessionTrack.scrollView.gestureRecognizers ?? []).filter {
            $0.delegate === sessionTrack
                && ($0 is UILongPressGestureRecognizer || $0 is UIPanGestureRecognizer)
        }
        precondition(badgeGestures.count == 2)
        precondition(badgeGestures.allSatisfy(\.isEnabled),
                     "Following exercise pages disabled dragging the session indicator")
        let selectionBeforeBrowsing = probe.selection
        for offset: CGFloat in [200, 80, 0] {
            sessionTrack.scrollView.setContentOffset(CGPoint(x: offset, y: 0), animated: false)
            sessionTrack.configure(tabs: probe.scopes.map {
                GlassPillItem(id: $0.id, title: $0.filterLabel, accent: .blue)
            }, position: probe.position)
            sessionTrack.setNeedsLayout()
            sessionTrack.layoutIfNeeded()
            precondition(abs(sessionTrack.scrollView.contentOffset.x - offset) < 1,
                         "An unchanged selection snapped the manually scrolled chips back")
            precondition(probe.selection == selectionBeforeBrowsing,
                         "Browsing chips changed the selected category")
        }
        sessionTrack.beginTracking(at: sessionTrack.center(for: 0))
        sessionTrack.track(at: sessionTrack.center(for: 2.2), velocity: 0)
        let draggedCenter = sessionTrack.indicator.center.x
        sessionTrack.configure(tabs: probe.scopes.map {
            GlassPillItem(id: $0.id, title: $0.filterLabel, accent: .blue)
        }, position: probe.position)
        precondition(sessionTrack.isTracking && !sessionTrack.scrollView.isScrollEnabled)
        precondition(abs(sessionTrack.indicator.center.x - draggedCenter) < 1,
                     "A page update interrupted the dragged session indicator")
        sessionTrack.finishTracking()
        try? await Task.sleep(for: .milliseconds(600))
        precondition(probe.selection == ExerciseFilterScope.types[2] && abs(probe.position - 2) < 0.01,
                     "Releasing the session indicator did not select Barbell")
        precondition(!sessionTrack.isTracking && sessionTrack.scrollView.isScrollEnabled,
                     "Releasing the indicator left the chip row unable to scroll")
        print("PASS: session row retains its browsing offset and its draggable indicator selects categories")
        probe.selectionChanges = []
        sessionButtons.first { $0.tag == 4 }!.sendActions(for: .touchUpInside)
        try? await Task.sleep(for: .milliseconds(100))
        precondition(abs(probe.position - 4) < 0.01, "A chip tap must show Cable within 100ms, rather than animate through other categories: \(probe.position)")
        print("MEASURE: selections during tap to Cable: \(probe.selectionChanges.map(\.filterLabel))")
        fflush(stdout)
        precondition(probe.selectionChanges.allSatisfy { $0 == ExerciseFilterScope.types[4] },
                     "A chip tap selects intermediate categories while the pager is animating")
        for index in [9, 1, 3, 0, 4] {
            sessionButtons.first { $0.tag == index }!.sendActions(for: .touchUpInside)
            try? await Task.sleep(for: .milliseconds(16))
        }
        try? await Task.sleep(for: .milliseconds(100))
        precondition(probe.selection == ExerciseFilterScope.types[4] && abs(probe.position - 4) < 0.01,
                     "Rapid chip taps must immediately display the final category")
        try? await Task.sleep(for: .milliseconds(500))
        precondition(probe.selection == ExerciseFilterScope.types[4] && abs(probe.position - 4) < 0.01,
                     "A stale scroll callback must not undo the final chip selection")
        print("MEASURE: distant and rapid chip taps display their final category within 100ms")
        func horizontalPager(in view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView,
               scroll.contentSize.width > scroll.bounds.width * 5 { return scroll }
            return view.subviews.lazy.compactMap { horizontalPager(in: $0) }.first
        }
        let pager = horizontalPager(in: host.view)!
        precondition(abs(pager.bounds.width - host.view.bounds.width) < 0.01,
                     "Exercise page viewport is cropped by session insets")
        // Deceleration must move only the lightweight badge; committing a
        // category midway rebuilds the session and changes the pager height.
        let heightBeforePaging = pager.bounds.height
        pager.setContentOffset(CGPoint(x: pager.bounds.width * 5, y: 0), animated: true)
        try? await Task.sleep(for: .milliseconds(100))
        print("MEASURE: in-flight page position \(probe.position), committed category \(probe.selection.filterLabel)")
        fflush(stdout)
        precondition(probe.position > 4.01 && probe.position < 4.99,
                     "The deceleration probe must sample between pages")
        precondition(probe.selection == ExerciseFilterScope.types[4],
                     "Deceleration commits intermediate categories before paging settles")
        print("MEASURE: pager height before/during paging: \(heightBeforePaging)/\(pager.bounds.height)")
        fflush(stdout)
        precondition(abs(pager.bounds.height - heightBeforePaging) < 1,
                     "Pager height changes while horizontal paging is in flight")
        try? await Task.sleep(for: .milliseconds(600))
        precondition(probe.selection == ExerciseFilterScope.types[5] && abs(probe.position - 5) < 0.01,
                     "Settled paging must commit the destination category")
        precondition(abs(pager.bounds.height - 1000) < 1,
                     "A taller destination must receive its full height once paging settles")
        probe.selection = ExerciseFilterScope.types[4]
        try? await Task.sleep(for: .milliseconds(200))
        let buildsBeforeSwipe = probe.pageBuilds
        var maximumChipLag: CGFloat = 0
        for frame in 1...24 {
            pager.setContentOffset(CGPoint(x: pager.bounds.width * (4 + CGFloat(frame) / 50), y: 0), animated: false)
            try? await Task.sleep(for: .milliseconds(20))
            let maximumOffset = max(sessionTrack.scrollView.contentSize.width - sessionTrack.bounds.width, 0)
            let expectedOffset = min(max(sessionTrack.center(for: probe.position).x - sessionTrack.bounds.midX, 0), maximumOffset)
            let renderedOffset = sessionTrack.scrollView.layer.presentation()?.bounds.origin.x ?? sessionTrack.scrollView.contentOffset.x
            maximumChipLag = max(maximumChipLag, abs(renderedOffset - expectedOffset))
        }
        print("MEASURE: maximum chip-row lag during paging: \(maximumChipLag) points")
        fflush(stdout)
        precondition(maximumChipLag < 2, "Chip text waits for the page to settle before repositioning")
        let rowOffsetAtRest = sessionTrack.scrollView.contentOffset.x
        try? await Task.sleep(for: .milliseconds(350))
        precondition(abs(sessionTrack.scrollView.contentOffset.x - rowOffsetAtRest) < 1,
                     "Chip row must not run a second centering animation after progress stops")
        let swipeBuilds = probe.pageBuilds - buildsBeforeSwipe
        print("MEASURE: page content builds during 24 swipe frames: \(swipeBuilds)")
        fflush(stdout)
        precondition(swipeBuilds == 0, "An adjacent swipe builds cold catalog pages while the finger is moving")
        pager.setContentOffset(CGPoint(x: pager.bounds.width * 5.4, y: 0), animated: false)
        try? await Task.sleep(for: .seconds(0.2))
        precondition(abs(probe.position - 5.4) < 0.01, "Partial page motion did not update badge progress")
        print("MEASURE: partial swipe position \(probe.position), committed category \(probe.selection.filterLabel)")
        fflush(stdout)
        precondition(probe.selection == ExerciseFilterScope.types[4],
                     "A partial swipe rebuilds the session by committing an intermediate category")
        pager.setContentOffset(CGPoint(x: pager.bounds.width * 6, y: 0), animated: true)
        try? await Task.sleep(for: .seconds(0.3))
        try? await Task.sleep(for: .seconds(0.6))
        precondition(probe.selection == ExerciseFilterScope.types[6], "Paging did not update selected exercise type: \(probe.selection)")
        precondition(abs(probe.position - 6) < 0.01)
        probe.selection = .all
        try? await Task.sleep(for: .seconds(0.3))
        precondition(abs(probe.position) < 0.01, "Returning to All did not return to first page")
        print("PASS: type selection pages results, partial swipes move badge, and paging selects Calisthenics")
        probe.scopes = [.all, .muscle("Chest"), .muscle("Biceps")]
        try? await Task.sleep(for: .seconds(0.3))
        probe.selection = .muscle("Biceps")
        try? await Task.sleep(for: .seconds(0.3))
        precondition(abs(probe.position - 2) < 0.01, "Muscle category did not select its page")
        probe.selection = .all
        probe.scopes = ExerciseFilterScope.types
        try? await Task.sleep(for: .seconds(0.3))
        precondition(abs(probe.position) < 0.01, "Switching filter modes retained stale page progress: \(probe.position), selection \(probe.selection)")
        print("PASS: muscle chips page to Biceps and switching back resets to All")
        fflush(stdout)
        exit(0)
    }
}

@MainActor
private final class ExercisePagingProbe: ObservableObject {
    @Published var selection: ExerciseFilterScope = .all {
        didSet { if selection != oldValue { selectionChanges.append(selection) } }
    }
    var selectionChanges: [ExerciseFilterScope] = []
    @Published var scopes = ExerciseFilterScope.types
    let progress = ExercisePageProgress()
    var position: CGFloat {
        get { progress.position }
        set { progress.position = newValue }
    }
    var pageBuilds = 0
    var renderedScopes = Set<ExerciseFilterScope>()
    func recordPageBuild(_ scope: ExerciseFilterScope) {
        pageBuilds += 1
        renderedScopes.insert(scope)
    }
}

private struct ExercisePagingHarness: View {
    @ObservedObject var probe: ExercisePagingProbe

    var body: some View {
        ScrollView(.vertical) {
            ExerciseTypeResultsPager(selection: $probe.selection, progress: probe.progress, scopes: probe.scopes) { scope in
                let _ = probe.recordPageBuild(scope)
                Text(scope.filterLabel)
                    .frame(maxWidth: .infinity, minHeight: scope == .all ? 700 : (scope == ExerciseFilterScope.types[5] ? 1000 : 400))
            }
            .padding(.horizontal, -20)
            .id(probe.scopes)
            .padding(.horizontal, 20)
        }
        .safeAreaInset(edge: .bottom) {
            ExerciseTypeScopePicker(selection: $probe.selection, progress: probe.progress, scopes: probe.scopes)
        }
    }
}
