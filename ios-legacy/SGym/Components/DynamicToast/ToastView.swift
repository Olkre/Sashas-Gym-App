import SwiftUI

extension View {
    func dynamicIslandToast(
        isPresented: Binding<Bool>,
        value: Toast,
        autoDismissAfter: TimeInterval = 10
    ) -> some View {
        modifier(
            DynamicIslandToastViewModifier(
                isPresented: isPresented,
                value: value,
                autoDismissAfter: autoDismissAfter
            )
        )
    }
}

struct DynamicIslandToastViewModifier: ViewModifier {
    @Binding var isPresented: Bool
    var value: Toast
    var autoDismissAfter: TimeInterval

    @State private var overlayWindow: PassThroughWindow?
    @State private var overlayController: CustomHostingView?
    @State private var dismissTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .background(WindowExtractor { mainWindow in
                createOverlayWindow(mainWindow)
            })
            .onChange(of: isPresented, initial: true) { _, newValue in
                guard let overlayWindow else { return }

                dismissTask?.cancel()
                dismissTask = nil

                if newValue {
                    presentToast()
                } else {
                    overlayWindow.isPresented = false
                    overlayController?.isStatusBarHidden = false
                }
            }
            .onChange(of: value.id) { _, _ in
                if isPresented { presentToast() }
            }
            .onChange(of: [value.title, value.message]) { _, _ in
                guard isPresented, let overlayWindow,
                      overlayWindow.toast?.id == value.id else { return }
                // Content edits preserve the emitter and original dismissal timer.
                overlayWindow.toast = value
            }
            .onChange(of: overlayWindow?.isPresented) { _, newValue in
                guard let newValue,
                      let overlayWindow,
                      overlayWindow.toast?.id == value.id,
                      newValue != isPresented else { return }

                dismissTask?.cancel()
                dismissTask = nil
                isPresented = false
            }
            .onDisappear(perform: releaseOverlayIfOwned)
    }

    private func createOverlayWindow(_ mainWindow: UIWindow) {
        guard let windowScene = mainWindow.windowScene else { return }

        if let window = windowScene.windows.first(where: { $0.tag == 1009 }) as? PassThroughWindow {
            window.frame = overlayWindowFrame(in: windowScene)
            window.isHidden = false
            overlayWindow = window
            overlayController = window.rootViewController as? CustomHostingView
            if isPresented { presentToast() }
            return
        }

        let overlayWindow = PassThroughWindow(windowScene: windowScene)
        overlayWindow.frame = overlayWindowFrame(in: windowScene)
        overlayWindow.backgroundColor = .clear
        overlayWindow.isHidden = false
        overlayWindow.isUserInteractionEnabled = true
        overlayWindow.tag = 1009

        let hostingController = CustomHostingView(rootView: ToastView(window: overlayWindow))
        hostingController.view.backgroundColor = .clear
        overlayWindow.rootViewController = hostingController

        self.overlayWindow = overlayWindow
        self.overlayController = hostingController
        if isPresented { presentToast() }
    }

    private func presentToast() {
        guard let overlayWindow else { return }
        dismissTask?.cancel()
        overlayWindow.isHidden = false
        overlayWindow.toast = value
        overlayWindow.isPresented = true
        overlayController?.isStatusBarHidden = true
        dismissTask = Task {
            do { try await Task.sleep(for: .seconds(autoDismissAfter)) }
            catch { return }
            guard !Task.isCancelled else { return }
            isPresented = false
        }
    }

    private func releaseOverlayIfOwned() {
        dismissTask?.cancel()
        dismissTask = nil

        guard let overlayWindow,
              overlayWindow.toast?.id == value.id else {
            self.overlayWindow = nil
            overlayController = nil
            return
        }

        overlayWindow.isPresented = false
        overlayWindow.toast = nil
        overlayController?.isStatusBarHidden = false
        overlayWindow.isHidden = true
        self.overlayWindow = nil
        overlayController = nil
    }

    private func overlayWindowFrame(in windowScene: UIWindowScene) -> CGRect {
        if #available(iOS 26, *) {
            windowScene.effectiveGeometry.coordinateSpace.bounds
        } else {
            windowScene.coordinateSpace.bounds
        }
    }
}

struct ToastView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var window: PassThroughWindow

    var body: some View {
        GeometryReader { proxy in
            let safeArea = proxy.safeAreaInsets
            let size = proxy.size
            let islandMetrics = dynamicIslandMetrics(fallbackSafeAreaTop: safeArea.top)
            let haveDynamicIsland = islandMetrics.hasDynamicIsland
            let dynamicIslandWidth: CGFloat = 120
            let dynamicIslandHeight: CGFloat = 36
            let topOffset = islandMetrics.topOffset
            let expandedWidth = size.width - 20
            let expandedHeight: CGFloat = haveDynamicIsland ? 96 : 76
            let scaleX: CGFloat = isExpanded ? 1 : (dynamicIslandWidth / expandedWidth)
            let scaleY: CGFloat = isExpanded ? 1 : (dynamicIslandHeight / expandedHeight)

            ZStack(alignment: .top) {
                if isExpanded {
                    DynamicIslandConfetti(
                        originX: size.width / 2,
                        originY: topOffset + (expandedHeight * 0.55)
                    )
                    .id(window.toast?.id)
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                }

                ConcentricRectangle(corners: .concentric(minimum: .fixed(30)), isUniform: true)
                    .fill(.black)
                    .overlay {
                        toastContent(haveDynamicIsland)
                            .frame(width: expandedWidth, height: expandedHeight)
                            .scaleEffect(x: scaleX, y: scaleY)
                    }
                    .frame(
                        width: isExpanded ? expandedWidth : dynamicIslandWidth,
                        height: isExpanded ? expandedHeight : dynamicIslandHeight
                    )
                    .offset(
                        y: haveDynamicIsland ? topOffset : (isExpanded ? safeArea.top + 10 : -80)
                    )
                    .opacity(haveDynamicIsland ? 1 : (isExpanded ? 1 : 0))
                    .animation(.linear(duration: 0.02).delay(isExpanded ? 0 : 0.28)) { content in
                        content.opacity(haveDynamicIsland ? (isExpanded ? 1 : 0) : 1)
                    }
                    .geometryGroup()
                    .contentShape(.rect)
                    .gesture(
                        DragGesture().onEnded { value in
                            if value.translation.height < 0 {
                                dismissToast()
                            }
                        }
                    )
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { frame in
                        window.toastHitFrame = frame
                    }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .ignoresSafeArea()
            .animation(reduceMotion ? nil : .bouncy(duration: 0.3, extraBounce: 0), value: isExpanded)
        }
    }

    @ViewBuilder
    private func toastContent(_ haveDynamicIsland: Bool) -> some View {
        if let toast = window.toast {
            HStack(spacing: 10) {
                Image(systemName: toast.symbol)
                    .font(toast.symbolFont)
                    .foregroundStyle(toast.symbolForegroundStyle.0, toast.symbolForegroundStyle.1)
                    .frame(width: 44)

                VStack(alignment: .leading, spacing: 4) {
                    if haveDynamicIsland {
                        Spacer(minLength: 0)
                    }

                    Text(toast.title)
                        .font(.callout)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)

                    Text(toast.message)
                        .font(.caption)
                        .foregroundStyle(.white.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, haveDynamicIsland ? 12 : 0)
                .lineLimit(2)

                Button(action: dismissToast) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, haveDynamicIsland ? 10 : 0)
            }
            .padding(.horizontal, 18)
            .compositingGroup()
            .blur(radius: reduceMotion || isExpanded ? 0 : 5)
            .opacity(isExpanded ? 1 : 0)
        }
    }

    private var isExpanded: Bool {
        window.isPresented
    }

    private func dynamicIslandMetrics(fallbackSafeAreaTop: CGFloat) -> (hasDynamicIsland: Bool, topOffset: CGFloat) {
        let statusBarHeight = window.windowScene?.statusBarManager?.statusBarFrame.height
        let topInset = statusBarHeight.flatMap { $0 > 0 ? $0 : nil } ?? fallbackSafeAreaTop

        // On iOS 26+ all supported devices have Dynamic Island or equivalent pill cutout.
        // For older versions fall back to checking the top inset (>= 44pt).
        let hasDynamicIsland: Bool
        if #available(iOS 26, *) {
            hasDynamicIsland = topInset >= 20
        } else {
            hasDynamicIsland = topInset >= 44
        }

        guard hasDynamicIsland else {
            return (false, fallbackSafeAreaTop + 10)
        }

        return (true, max(11, topInset - 48))
    }

    private func dismissToast() {
        window.isPresented = false
    }
}
