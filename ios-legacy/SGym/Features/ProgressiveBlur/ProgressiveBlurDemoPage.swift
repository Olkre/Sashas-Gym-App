import SwiftUI

/// Local test feeds with a screen-aligned blur ramp, independent of scroll position.
struct ProgressiveBlurDemoPage: View {
    private let photos = [
        (asset: "BlurDemoCoast", title: "Coast", subtitle: "Where the ocean meets the sky"),
        (asset: "BlurDemoMountains", title: "Mountains", subtitle: "A little closer to the clouds"),
        (asset: "BlurDemoForest", title: "Forest", subtitle: "Take the quiet path"),
        (asset: "BlurDemoDesert", title: "Desert", subtitle: "Lines drawn by the wind")
    ]
    @Environment(\.displayScale) private var displayScale
    @State private var blurHeight: CGFloat = 220
    @State private var maximumRadius: CGFloat = 28
    @State private var easing: CGFloat = 1
    @State private var backgroundFade: CGFloat = 0.25
    @State private var searchText = ""
    @State private var approach = BlurApproach.shader
    @State private var feedStyle = BlurDemoFeed.exercises
    @State private var limitToBottom = true
    @State private var halfResolution = true
    @State private var scrollOffset: CGFloat = 0
    @State private var selectedScope = ExerciseFilterScope.all
    @StateObject private var chipProgress = ExercisePageProgress()

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                demoFeed(width: viewport.size.width)
                    .visualEffect { [blurHeight, maximumRadius, easing, displayScale, approach] content, geometry in
                        // Blur the composed feed, including card silhouettes and the gaps.
                        // The ramp stays fixed in the viewport while the feed scrolls.
                        let originY = geometry.frame(in: .named("blurDemoViewport")).minY
                        let rampHeight = min(blurHeight, viewport.size.height)
                        let startY = viewport.size.height - rampHeight
                        return content
                            .layerEffect(
                                ShaderLibrary.progressivePhotoBlur(
                                    .float(originY), .float(startY), .float(rampHeight),
                                    .float(maximumRadius), .float(easing), .float(displayScale), .float2(1, 0)
                                ),
                                maxSampleOffset: CGSize(width: maximumRadius, height: 0),
                                isEnabled: approach == .shader && maximumRadius > 0
                            )
                            .layerEffect(
                                ShaderLibrary.progressivePhotoBlur(
                                    .float(originY), .float(startY), .float(rampHeight),
                                    .float(maximumRadius), .float(easing), .float(displayScale), .float2(0, 1)
                                ),
                                maxSampleOffset: CGSize(width: 0, height: maximumRadius),
                                isEnabled: approach == .shader && maximumRadius > 0
                            )
                    }
            }
            .id(feedStyle)
            .coordinateSpace(name: "blurDemoViewport")
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .scrollEdgeEffectHidden(approach != .native, for: .bottom)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                scrollOffset = offset
            }
            .overlay(alignment: .topLeading) {
                if approach == .optimized && maximumRadius > 0 {
                    optimizedBlur(viewport: viewport.size)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [.clear, feedBackground.opacity(backgroundFade)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: min(blurHeight, viewport.size.height))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .scrollDismissesKeyboard(.interactively)
            .overlay {
                if feedIsEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            .clipped()
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 12) {
                Picker("Blur approach", selection: $approach) {
                    ForEach(BlurApproach.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                VStack(spacing: 12) {
                    adjustmentSlider("Height", value: $blurHeight, range: 60...420, step: 1,
                                     readout: "\(Int(blurHeight)) pt")
                    adjustmentSlider("Strength", value: $maximumRadius, range: 0...60, step: 1,
                                     readout: "\(Int(maximumRadius)) pt")
                    adjustmentSlider("Easing", value: $easing, range: 0.25...4, step: 0.05,
                                     readout: String(format: "%.2f×", Double(easing)))
                        .accessibilityHint("Lower values spread blur earlier. Higher values concentrate blur at the bottom.")
                }
                .disabled(approach == .native)

                adjustmentSlider("BG fade", value: $backgroundFade, range: 0...1, step: 0.01,
                                 readout: "\(Int((backgroundFade * 100).rounded()))%")
                    .accessibilityHint("Add a separate gradient toward the current system background color. Works in every blur mode.")

                HStack(spacing: 20) {
                    Toggle("Bottom only", isOn: $limitToBottom)
                        .accessibilityHint("Render just the bottom blur region and its sampling margin.")
                    Toggle("½ resolution", isOn: $halfResolution)
                        .accessibilityHint("Rasterize the blur at half width and height, then scale it back up.")
                }
                .font(.caption)
                .disabled(approach != .optimized)

                Text("iOS manages Native blur. Optimization switches apply to Optimized.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(.regularMaterial)
        }
        .ignoresSafeArea(edges: .bottom)
        .background(feedBackground)
        .navigationTitle("Progressive Blur")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .toolbar, prompt: feedStyle == .exercises ? "Search exercises" : "Search photos")
        .toolbar {
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Background", selection: $feedStyle) {
                        ForEach(BlurDemoFeed.allCases) { feed in
                            Text(feed.rawValue).tag(feed)
                        }
                    }
                } label: {
                    Image(systemName: "square.stack")
                }
                .accessibilityLabel("Demo background")
                .accessibilityValue(feedStyle.rawValue)
            }
        }
        .toolbarBackground(.hidden, for: .bottomBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ExerciseTypeScopePicker(
                selection: $selectedScope,
                progress: chipProgress,
                scopes: ExerciseFilterScope.types
            )
        }
        .onChange(of: feedStyle) { _, _ in
            scrollOffset = 0
        }
        .onChange(of: selectedScope) { _, scope in
            if let index = ExerciseFilterScope.types.firstIndex(of: scope) {
                chipProgress.position = CGFloat(index)
            }
        }
    }

    private var feedBackground: Color {
        Color(feedStyle == .exercises ? .systemGroupedBackground : .systemBackground)
    }

    private var feedIsEmpty: Bool {
        feedStyle == .exercises ? filteredExerciseSections.isEmpty : filteredPhotos.isEmpty
    }

    @ViewBuilder
    private func demoFeed(width: CGFloat) -> some View {
        switch feedStyle {
        case .exercises: exerciseFeed(width: width)
        case .photos: photoFeed(width: width)
        }
    }

    // Fixed rows keep the scrolling source and optimized copy identical.
    // This fixture is intentionally independent of workout data and networking.
    private func exerciseFeed(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(filteredExerciseSections, id: \.title) { section in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        if section.title == "Recommended" {
                            Image(systemName: "sparkles")
                                .foregroundStyle(.indigo)
                                .font(.headline)
                        }
                        Text(section.title)
                            .font(.title3.weight(.bold))
                    }
                    HStack(spacing: 6) {
                        ForEach(section.numbers, id: \.self) { number in
                            exerciseCard(number: number)
                                .frame(width: max(0, (width - 52) / 3), height: 84)
                        }
                    }
                }
            }
        }
        .frame(width: max(0, width - 40), alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, blurHeight + 24)
        .background(feedBackground)
    }

    private func exerciseCard(number: Int) -> some View {
        let colors: [Color] = [.blue, .pink, .green, .cyan, .purple, .orange]
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "dumbbell.fill")
                    .foregroundStyle(colors[number % colors.count])
                    .font(.system(size: 18, weight: .semibold))
                Spacer(minLength: 0)
                Text("never")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text("Exercise \(number)")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var filteredExerciseSections: [(title: String, numbers: [Int])] {
        let sections = [
            (title: "Recommended", numbers: [0, 1, 10]),
            (title: "Chest", numbers: [0, 10, 100]),
            (title: "Shoulders", numbers: [1, 101, 11]),
            (title: "Back", numbers: [3, 4, 9]),
            (title: "Arms", numbers: [5, 7, 12]),
            (title: "Legs", numbers: [6, 8, 13]),
            (title: "Core", numbers: [14, 15, 16])
        ]
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sections }
        return sections.compactMap { section in
            let numbers = section.numbers.filter {
                section.title.localizedStandardContains(query)
                    || "Exercise \($0)".localizedStandardContains(query)
            }
            return numbers.isEmpty ? nil : (title: section.title, numbers: numbers)
        }
    }

    private func photoFeed(width: CGFloat) -> some View {
        VStack(spacing: 16) {
            ForEach(filteredPhotos, id: \.asset) { photo in
                Image(photo.asset)
                    .resizable()
                    .scaledToFill()
                    .frame(width: max(0, width - 40), height: 360)
                    .clipped()
                    .overlay(alignment: .bottomLeading) {
                        ZStack(alignment: .bottomLeading) {
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.65)],
                                startPoint: .center,
                                endPoint: .bottom
                            )
                            VStack(alignment: .leading, spacing: 4) {
                                Text(photo.title)
                                    .font(.title2.weight(.semibold))
                                Text(photo.subtitle)
                                    .font(.subheadline)
                            }
                            .foregroundStyle(.white)
                            .padding(24)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(photo.title). \(photo.subtitle)")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        // Let the final photo scroll all the way above the blurred region.
        .padding(.bottom, blurHeight + 24)
        .background(feedBackground)
    }

    /// A bounded copy of the visible feed: rasterize before blurring, then upscale.
    /// The clean scrolling feed stays underneath and owns gestures/accessibility.
    private func optimizedBlur(viewport: CGSize) -> some View {
        let rampHeight = min(blurHeight, viewport.height)
        let startY = viewport.height - rampHeight
        let scale: CGFloat = halfResolution ? 0.5 : 1
        // All edges have a full sampling margin; crop it away after filtering.
        let regionTop = limitToBottom ? startY : 0
        let sourceTop = regionTop - maximumRadius
        let sourceHeight = viewport.height - regionTop + 2 * maximumRadius
        let sourceWidth = viewport.width + 2 * maximumRadius
        let scaledRadius = maximumRadius * scale

        return demoFeed(width: viewport.width)
            .offset(y: -scrollOffset - sourceTop)
            .frame(width: viewport.width, height: sourceHeight, alignment: .topLeading)
            .padding(.horizontal, maximumRadius)
            .background(feedBackground)
            .clipped()
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: sourceWidth * scale, height: sourceHeight * scale, alignment: .topLeading)
            .clipped()
            .drawingGroup(opaque: true)
            .layerEffect(
                ShaderLibrary.progressivePhotoBlur(
                    .float(sourceTop * scale), .float(startY * scale), .float(rampHeight * scale),
                    .float(scaledRadius), .float(easing), .float(displayScale), .float2(1, 0)
                ),
                maxSampleOffset: CGSize(width: scaledRadius, height: 0)
            )
            .layerEffect(
                ShaderLibrary.progressivePhotoBlur(
                    .float(sourceTop * scale), .float(startY * scale), .float(rampHeight * scale),
                    .float(scaledRadius), .float(easing), .float(displayScale), .float2(0, 1)
                ),
                maxSampleOffset: CGSize(width: 0, height: scaledRadius)
            )
            .scaleEffect(1 / scale, anchor: .topLeading)
            .frame(width: sourceWidth, height: sourceHeight, alignment: .topLeading)
            .offset(x: -maximumRadius, y: -maximumRadius)
            .frame(width: viewport.width, height: viewport.height - regionTop, alignment: .topLeading)
            .clipped()
            .offset(y: regionTop)
    }

    private var filteredPhotos: [(asset: String, title: String, subtitle: String)] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return photos }
        return photos.filter {
            $0.title.localizedStandardContains(query) || $0.subtitle.localizedStandardContains(query)
        }
    }

    private func adjustmentSlider(
        _ title: String,
        value: Binding<CGFloat>,
        range: ClosedRange<CGFloat>,
        step: CGFloat,
        readout: String
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.subheadline)
                .frame(width: 64, alignment: .leading)
            Slider(value: value, in: range, step: step) {
                Text(title)
            }
            .accessibilityValue(readout)
            Text(readout)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)
        }
    }
}

private enum BlurDemoFeed: String, CaseIterable, Identifiable {
    case exercises = "Exercise cards"
    case photos = "Photos"

    var id: Self { self }
}

private enum BlurApproach: String, CaseIterable, Identifiable, Sendable {
    case native = "Native"
    case shader = "Shader"
    case optimized = "Optimized"

    var id: Self { self }
}

#Preview {
    NavigationStack {
        ProgressiveBlurDemoPage()
    }
}
