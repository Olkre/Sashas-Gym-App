import SwiftUI

struct PagingTransitionCover<Hero: View, Content: View>: View {
    var config: TransitionConfig = .init()
    var itemCount: Int
    @Binding var selectedIndex: Int
    @Binding var showFullScreenCover: Bool
    @Binding var hiddenSourceIndex: Int?
    var sourceRects: [Int: CGRect]
    @ViewBuilder var hero: (_ index: Int, _ isExpanded: Bool, _ dismiss: (() -> Void)?) -> Hero
    @ViewBuilder var content: (_ index: Int, _ safeArea: EdgeInsets, _ dismiss: @escaping () -> Void) -> Content

    @State private var animateContents: Bool = false
    @State private var pagingEnabled: Bool = false
    @State private var currentTab: Int
    @State private var dragScale: CGFloat = 1
    @State private var safeArea: EdgeInsets = .init()

    private var activeSourceRect: CGRect {
        sourceRects[pagingEnabled ? currentTab : selectedIndex] ?? .zero
    }

    init(
        config: TransitionConfig = .init(),
        itemCount: Int,
        selectedIndex: Binding<Int>,
        showFullScreenCover: Binding<Bool>,
        hiddenSourceIndex: Binding<Int?>,
        sourceRects: [Int: CGRect],
        @ViewBuilder hero: @escaping (_ index: Int, _ isExpanded: Bool, _ dismiss: (() -> Void)?) -> Hero,
        @ViewBuilder content: @escaping (_ index: Int, _ safeArea: EdgeInsets, _ dismiss: @escaping () -> Void) -> Content
    ) {
        self.config = config
        self.itemCount = itemCount
        self._selectedIndex = selectedIndex
        self._showFullScreenCover = showFullScreenCover
        self._hiddenSourceIndex = hiddenSourceIndex
        self.sourceRects = sourceRects
        self.hero = hero
        self.content = content
        self._currentTab = State(initialValue: selectedIndex.wrappedValue)
    }

    var body: some View {
        let sourceRect = activeSourceRect
        let cornerRadius = animateContents ? config.detailCornerRadius : config.cardCornerRadius

        Group {
            if pagingEnabled {
                TabView(selection: $currentTab) {
                    ForEach(0..<itemCount, id: \.self) { index in
                        pageView(for: index, sourceRect: sourceRect)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .transition(.identity)
                .onChange(of: currentTab) { _, newValue in
                    selectedIndex = newValue
                    hiddenSourceIndex = newValue
                }
            } else {
                pageView(for: selectedIndex, sourceRect: sourceRect)
                    .transition(.identity)
            }
        }
        .background(AppTheme.exerciseBackground)
        .mask(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: cornerRadius)
                .frame(
                    width: animateContents ? nil : sourceRect.width,
                    height: animateContents ? nil : sourceRect.height
                )
                .offset(
                    x: animateContents ? 0 : sourceRect.minX,
                    y: animateContents ? 0 : sourceRect.minY
                )
        }
        .overlay(alignment: .topLeading) {
            dismissButton(sourceRect: sourceRect)
        }
        .overlay(alignment: .bottom) {
            if animateContents && pagingEnabled {
                PaginationDots(
                    itemCount: itemCount,
                    currentTab: $currentTab,
                    selectedIndex: $selectedIndex,
                    animation: config.animation
                )
                .padding(.bottom, max(safeArea.bottom + 1, 17))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.28, extraBounce: 0), value: pagingEnabled)
        .scaleEffect(dragScale)
        .ignoresSafeArea()
        .gesture(
            AppStoreGesture {
                handleGesture($0)
            }
        )
        .onGeometryChange(for: EdgeInsets.self) {
            $0.safeAreaInsets
        } action: { newValue in
            safeArea = newValue
        }
        .task {
            guard !animateContents else { return }
            withAnimation(config.animation) {
                animateContents = true
            } completion: {
                pagingEnabled = true
            }
        }
        .presentationBackground {
            Rectangle()
                .fill(.ultraThinMaterial)
                .opacity(animateContents ? 1 : 0)
        }
    }

    @ViewBuilder
    private func pageView(for index: Int, sourceRect: CGRect) -> some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Rectangle()
                    .foregroundStyle(.clear)
                    .overlay { hero(index, animateContents, dismiss) }
                    .contentShape(.rect)
                    .frame(
                        width: animateContents ? nil : sourceRect.width,
                        height: animateContents ? config.detailCardHeight : sourceRect.height
                    )
                    .offset(
                        x: animateContents ? 0 : sourceRect.minX,
                        y: animateContents ? 0 : sourceRect.minY
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .visualEffect { [animateContents] content, proxy in
                        let minY = proxy.frame(in: .scrollView).minY
                        let height = animateContents ? (proxy.size.height + 10) : 0

                        return content
                            .offset(y: -minY > height ? -(minY + height) : 0)
                            .offset(y: minY > 0 ? -minY : 0)
                    }
                    .zIndex(1000)

                content(index, safeArea, dismiss)
            }
        }
        .background(AppTheme.exerciseBackground)
        .ignoresSafeArea(.container, edges: .top)
    }

    private func dismissButton(sourceRect: CGRect) -> some View {
        Button(action: dismiss) {
            Image(systemName: "xmark")
                .frame(width: 20, height: 30)
                .contentShape(.circle)
        }
        .buttonStyle(.glass)
        .padding(.trailing, 15)
        .animation(.linear(duration: 0.15)) {
            $0.opacity(animateContents ? 1 : 0)
        }
        .opacity((dragScale - 0.95) / 0.05)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .frame(
            width: animateContents ? nil : sourceRect.width,
            height: animateContents ? config.detailCardHeight : sourceRect.height
        )
        .offset(
            x: animateContents ? 0 : sourceRect.minX,
            y: animateContents ? safeArea.top : sourceRect.minY
        )
    }

    private func handleGesture(_ gesture: UIPanGestureRecognizer) {
        let state = gesture.state
        let translationY = gesture.translation(in: gesture.view).y

        if state == .began || state == .changed {
            let progress = max(min(translationY / config.detailCardHeight, 1), 0)
            dragScale = 1 - (progress * 0.2)
        } else if dragScale < 0.9 {
            dismiss()
        } else {
            withAnimation(config.animation) {
                dragScale = 1
            }
        }
    }

    private func dismiss() {
        selectedIndex = currentTab
        pagingEnabled = false
        hiddenSourceIndex = nil

        withAnimation(config.animation, completionCriteria: .removed) {
            dragScale = 1
            animateContents = false
        } completion: {
            withoutAnimation {
                showFullScreenCover = false
            }
        }
    }
}

private struct PaginationDots: View {
    var itemCount: Int
    @Binding var currentTab: Int
    @Binding var selectedIndex: Int
    var animation: Animation

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<itemCount, id: \.self) { index in
                Button {
                    select(index)
                } label: {
                    Circle()
                        .fill(index == currentTab ? Color.primary : Color.secondary.opacity(0.35))
                        .frame(width: index == currentTab ? 7 : 6, height: index == currentTab ? 7 : 6)
                        .frame(width: 13, height: 24)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Page \(index + 1)")
                .accessibilityAddTraits(index == currentTab ? .isSelected : [])
                .animation(.smooth(duration: 0.2, extraBounce: 0), value: currentTab)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func select(_ index: Int) {
        guard index != currentTab else { return }

        withAnimation(animation) {
            currentTab = index
            selectedIndex = index
        }
    }
}
