import SwiftUI
import UIKit
import Darwin

struct AppCardItem: Identifiable { let id: Int }
struct AddExerciseGroup { let cards: [AppCardItem] }
struct AddExerciseTile: View {
    let card: AppCardItem
    var searchQuery: String = ""
    let add: () -> Void
    var body: some View {
        Button(action: add) {
            VStack(alignment: .leading, spacing: 8) {
                HStack { Image(systemName: "dumbbell").frame(width: 30, height: 30); Spacer(); Text("never") }
                Text("Exercise \(card.id)")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(10)
            .frame(width: 124, height: 86, alignment: .topLeading)
            .background(Color.red, in: RoundedRectangle(cornerRadius: 15))
        }.buttonStyle(.plain)
    }
}
// Mix short and long categories; a row-wide shader blanks the longer rows.
// Load them after presentation to exercise the same height update as the app.
struct CatalogFixture: View {
    @State private var selection = 0
    let progress = ExercisePageProgress()
    let displayedQuery = ""
    @State var exerciseBlurViewportHeight: CGFloat = 0
    @State private var loaded = false
    func addExercise(_ card: AppCardItem) {}
    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 22) {
                Color.clear.frame(height: 180)
                ExerciseTypeResultsPager(selection: $selection, progress: progress, scopes: [0, 1, 2]) { _ in
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(0..<(loaded ? 10 : 0), id: \.self) { category in
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Category \(category)").frame(height: 28).padding(.horizontal, 20)
                                let count = [20, 40, 4, 100, 50, 6, 60, 32, 80, 7][category]
                                categoryRow(group: .init(cards: (0..<count).map { .init(id: category * 100 + $0) }))
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 200)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { exerciseBlurViewportHeight = $0 }
        .modifier(ProductionDockPlacement(exerciseBlurViewportHeight: exerciseBlurViewportHeight))
        .task { try? await Task.sleep(for: .milliseconds(150)); loaded = true }
    }
}

@main struct CatalogRegression: App {
    var body: some Scene {
        WindowGroup { Text("Catalog checks").task { await check() } }
    }
    @MainActor func check() async {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: CatalogFixture())
        window.rootViewController = host
        window.makeKeyAndVisible()
        try? await Task.sleep(for: .seconds(1))
        func allViews(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(allViews) }
        let backdrops = allViews(host.view).compactMap { $0 as? UIVisualEffectView }
        precondition(backdrops.count == 1, "The catalog must use exactly one dock backdrop")
        precondition(backdrops[0].layer.mask?.bounds.height == SessionExerciseBottomBlur.height,
                     "The progressive backdrop mask must cover only the dock strip")
        let backdropFrame = backdrops[0].convert(backdrops[0].bounds, to: host.view)
        print("MEASURE: dock bottom \(backdropFrame.maxY), screen bottom \(host.view.bounds.maxY)")
        fflush(stdout)
        precondition(abs(backdropFrame.maxY - host.view.bounds.maxY) < 1,
                     "The backdrop must reach the physical screen bottom, including the home indicator")
        precondition(!backdrops[0].isUserInteractionEnabled, "The backdrop must not intercept scrolling")
        let scroll = allViews(host.view).compactMap { $0 as? UIScrollView }.first!
        for offset in stride(from: 0, through: 1100, by: 220) {
            scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            try? await Task.sleep(for: .milliseconds(250))
            let views = allViews(host.view)
            let rows = views.compactMap { $0 as? UIScrollView }.filter {
                $0 !== scroll && $0.bounds.height < 150 && $0.bounds.height > 40
                && $0.convert($0.bounds, to: host.view).intersects(host.view.bounds.insetBy(dx: 0, dy: 100))
            }
            precondition(!rows.isEmpty, "No category rows in viewport at offset \(offset)")
            let format = UIGraphicsImageRendererFormat()
            format.preferredRange = .standard
            let renderer = UIGraphicsImageRenderer(size: host.view.bounds.size, format: format)
            let image = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
            let cg = image.cgImage!
            let data = cg.dataProvider!.data! as Data
            precondition(cg.bitsPerPixel == 32 && cg.bitmapInfo.contains(.byteOrder32Little))
            for row in rows {
                let frame = row.convert(row.bounds, to: host.view)
                let x = Int(40 * image.scale)
                let y = Int((frame.minY + 35) * image.scale)
                let pixel = y * cg.bytesPerRow + x * 4
                let red = data[pixel + 2]
                let green = data[pixel + 1]
                precondition(red > 120 && Int(red) > Int(green) + 15, "Category has data but renders no exercise tiles at offset \(offset): red \(red), green \(green)")
            }
            print("MEASURE: offset \(offset), \(rows.count) visible category rows contain exercise tiles")
        }
        print("PASS: every visible session category renders its exercises while scrolling")
        fflush(stdout)
        exit(0)
    }
}
