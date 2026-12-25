import SwiftUI

/// Single source of truth for whether the main tab bar is hidden.
///
/// Inputs (chat focus, scroll direction) only record what the bar *should* do;
/// a change is committed after it has stayed stable for `settleDelay`, so a
/// focus change racing a scroll event, or scroll jitter, can't flip the bar
/// several times inside one transition. Every commit runs in one spring
/// transaction so the system tab bar slides from the bottom edge, and a new
/// commit retargets the in-flight spring instead of popping.
@Observable
final class TabBarVisibilityController {
    private(set) var isHidden = false

    /// Set from `accessibilityReduceMotion`; commits then apply without the slide.
    @ObservationIgnored var reduceMotion = false

    @ObservationIgnored private var isInputFocused = false
    @ObservationIgnored private var isScrollingDown = false
    @ObservationIgnored private var requestedHidden = false
    @ObservationIgnored private var pendingCommit: Task<Void, Never>?
    @ObservationIgnored private var lastCommit: ContinuousClock.Instant?

    private let settleDelay: Duration
    /// Scroll direction is ignored this long after a commit: the bar's slide
    /// changes the scroll view's insets, which must not read as a reversal.
    private let scrollCooldown: Duration

    init(settleDelay: Duration = .milliseconds(120), scrollCooldown: Duration = .milliseconds(450)) {
        self.settleDelay = settleDelay
        self.scrollCooldown = scrollCooldown
    }

    var animation: Animation? {
        reduceMotion ? nil : .spring(duration: 0.4, bounce: 0)
    }

    func inputFocusChanged(_ focused: Bool) {
        isInputFocused = focused
        // Focus changes restart the scroll heuristic, matching the bar
        // reappearing when the keyboard goes away.
        isScrollingDown = false
        request(hidden: focused)
    }

    func scrollDirectionChanged(scrollingDown: Bool) {
        if let lastCommit, ContinuousClock.now - lastCommit < scrollCooldown { return }
        isScrollingDown = scrollingDown
        request(hidden: isInputFocused || scrollingDown)
    }

    /// Shows the bar now, skipping the debounce. Used when navigation needs
    /// the bar back immediately (tab switch, pushed detail screen).
    func reveal() {
        pendingCommit?.cancel()
        pendingCommit = nil
        isInputFocused = false
        isScrollingDown = false
        requestedHidden = false
        commit(hidden: false)
    }

    private func request(hidden: Bool) {
        guard hidden != requestedHidden else { return }
        requestedHidden = hidden
        pendingCommit?.cancel()
        pendingCommit = nil
        // Toggling back to the committed state just drops the pending change.
        guard hidden != isHidden else { return }
        pendingCommit = Task { [weak self, settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
            self?.commit(hidden: hidden)
        }
    }

    private func commit(hidden: Bool) {
        guard hidden != isHidden else { return }
        lastCommit = .now
        withAnimation(animation) {
            isHidden = hidden
        }
    }
}
