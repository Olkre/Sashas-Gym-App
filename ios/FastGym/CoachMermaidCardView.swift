import UIKit
import WebKit
import SwiftUI
import Charts

/// Renders a Mermaid diagram using Pele (`pele.global.js` bundled locally) inside a self-sizing WKWebView.
@MainActor
final class CoachMermaidCardView: UIView, WKScriptMessageHandler {
    private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
        weak var target: WKScriptMessageHandler?
        init(_ target: WKScriptMessageHandler) { self.target = target }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(userContentController, didReceive: message)
        }
    }

    private let source: String
    private var chartHost: UIHostingController<CoachXYChartView>?
    private var webView: WKWebView?
    private var heightConstraint: NSLayoutConstraint?
    private let fallbackLabel = CoachStyle.label("", font: .monospacedSystemFont(ofSize: 12, weight: .regular), color: .secondaryLabel, lines: 0)

    init(source: String) {
        self.source = source
        super.init(frame: .zero)
        buildUI()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: CoachMermaidCardView, _) in
            view.loadDiagram()
        }
    }

    required init?(coder: NSCoder) { nil }

    private func buildUI() {
        if let chart = CoachXYChart.parse(source) {
            let host = UIHostingController(rootView: CoachXYChartView(chart: chart))
            chartHost = host
            let view = host.view!
            view.backgroundColor = .clear
            view.accessibilityLabel = chart.accessibility
            view.heightAnchor.constraint(equalToConstant: 250).isActive = true
            pin(CoachCardViews.surface(view, padding: 12))
            return
        }
        fallbackLabel.text = source
        fallbackLabel.isHidden = true

        guard let peleURL = Bundle.main.url(forResource: "pele.global", withExtension: "js"),
              let peleScript = try? String(contentsOf: peleURL, encoding: .utf8) else {
            fallbackLabel.isHidden = false
            pin(CoachCardViews.surface(fallbackLabel, padding: 12))
            return
        }

        let controller = WKUserContentController()
        controller.add(WeakMessageHandler(self), name: "peleBridge")
        controller.addUserScript(WKUserScript(source: peleScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let config = WKWebViewConfiguration()
        config.userContentController = controller

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = true
        wv.scrollView.bounces = false
        wv.scrollView.showsVerticalScrollIndicator = false
        wv.scrollView.showsHorizontalScrollIndicator = true
        wv.translatesAutoresizingMaskIntoConstraints = false

        let height = wv.heightAnchor.constraint(equalToConstant: 140)
        height.priority = .defaultHigh
        height.isActive = true

        self.webView = wv
        self.heightConstraint = height

        let stack = CoachStyle.stack([wv, fallbackLabel], spacing: 0)
        pin(CoachCardViews.surface(stack, padding: 10))
        loadDiagram()
    }

    private func loadDiagram() {
        guard let webView else { return }
        let isDark = traitCollection.userInterfaceStyle == .dark
        let bg = isDark ? "#1c1c1e" : "#ffffff"
        let fg = isDark ? "#f5f5f7" : "#111827"
        let muted = isDark ? "#a1a1aa" : "#6b7280"
        let surface = isDark ? "#2c2c2e" : "#f3f4f6"
        let surfaceAlt = isDark ? "#3a3a3c" : "#e5e7eb"
        let border = isDark ? "#3f3f46" : "#d1d5db"
        let accent = Theme.exerciseAccent.hexString

        let encodedSource = (try? JSONSerialization.data(withJSONObject: [source]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"

        let html = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>
          :root {
            --pele-bg: \(bg);
            --pele-fg: \(fg);
            --pele-muted: \(muted);
            --pele-line: \(fg);
            --pele-surface: \(surface);
            --pele-surface-alt: \(surfaceAlt);
            --pele-border: \(border);
            --pele-accent: \(accent);
            --pele-font: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
            --pele-radius: 8px;
          }
          html, body {
            margin: 0;
            padding: 0;
            background: transparent;
            color: var(--pele-fg);
            font-family: var(--pele-font);
          }
          #diagram {
            width: 100%;
            overflow-x: auto;
          }
          #diagram svg {
            display: block;
            max-width: 100%;
            height: auto;
            margin: 0 auto;
          }
        </style>
        </head>
        <body>
          <div id="diagram" class="pele"></div>
          <script>
            (function() {
              try {
                var src = \(encodedSource)[0];
                var host = document.getElementById('diagram');
                var mounted = window.pele.mount(host, src, {
                  responsive: true,
                  zoom: false,
                  onError: function() {
                    window.webkit.messageHandlers.peleBridge.postMessage({ error: true });
                  }
                });
                if (mounted && mounted.error) {
                  window.webkit.messageHandlers.peleBridge.postMessage({ error: true });
                  return;
                }
                requestAnimationFrame(function() {
                  var h = Math.ceil(Math.max(host.scrollHeight, document.body.scrollHeight, 60));
                  window.webkit.messageHandlers.peleBridge.postMessage({ height: h });
                });
              } catch (e) {
                window.webkit.messageHandlers.peleBridge.postMessage({ error: true });
              }
            })();
          </script>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if body["error"] as? Bool == true {
            webView?.isHidden = true
            fallbackLabel.isHidden = false
            return
        }
        if let height = body["height"] as? CGFloat, height > 0 {
            heightConstraint?.constant = min(height + 4, 680)
            invalidateIntrinsicContentSize()
        }
    }
}

private extension UIColor {
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

struct CoachXYChart {
    struct Series { let kind: String; let values: [Double] }
    var title = ""
    var yLabel = ""
    var labels: [String] = []
    var series: [Series] = []
    var range: ClosedRange<Double>?
    var accessibility: String { ([title, yLabel] + series.map { $0.kind + ": " + zip(labels, $0.values).map { pair in "\(pair.0): \(pair.1)" }.joined(separator: ", ") }).filter { !$0.isEmpty }.joined(separator: ". ") }

    static func parse(_ source: String) -> CoachXYChart? {
        let lines = source.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let header = lines.first, ["xychart-beta", "barChart", "lineChart"].contains(header) else { return nil }
        var chart = CoachXYChart()
        func unquote(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        for line in lines.dropFirst() {
            if line.hasPrefix("title ") { chart.title = unquote(String(line.dropFirst(6))) }
            else if line.hasPrefix("x-axis "), let start = line.firstIndex(of: "["), line.hasSuffix("]") {
                chart.labels = line[line.index(after: start)..<line.index(before: line.endIndex)].components(separatedBy: ",").map(unquote)
            } else if line.hasPrefix("y-axis") {
                var rest = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                if rest.hasPrefix("\""), let end = rest.dropFirst().firstIndex(of: "\"") { chart.yLabel = String(rest[rest.index(after: rest.startIndex)..<end]); rest = String(rest[rest.index(after: end)...]) }
                let parts = rest.replacingOccurrences(of: "-->", with: " ").replacingOccurrences(of: "|", with: " ").split(whereSeparator: { $0.isWhitespace })
                let nums = parts.compactMap { Double($0) }
                guard nums.count == parts.count, nums.allSatisfy({ $0.isFinite }) else { return nil }
                if !nums.isEmpty { guard nums.count >= 2, let lo = nums.min(), let hi = nums.max(), lo < hi else { return nil }; chart.range = lo...hi }
            } else if line.hasPrefix("bar ") || line.hasPrefix("line ") {
                guard let start = line.firstIndex(of: "["), line.hasSuffix("]") else { return nil }
                let parts = line[line.index(after: start)..<line.index(before: line.endIndex)].components(separatedBy: ",")
                let values = parts.compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                guard values.count == parts.count, values.allSatisfy({ $0.isFinite }) else { return nil }
                chart.series.append(Series(kind: line.hasPrefix("bar ") ? "bar" : "line", values: values))
            } else { return nil }
        }
        guard !chart.labels.isEmpty, chart.labels.allSatisfy({ !$0.isEmpty }), !chart.series.isEmpty, chart.series.allSatisfy({ $0.values.count == chart.labels.count }) else { return nil }
        if let range = chart.range, let lo = chart.series.flatMap(\.values).min(), let hi = chart.series.flatMap(\.values).max() {
            chart.range = min(range.lowerBound, lo)...max(range.upperBound, hi)
        }
        return chart
    }
}

private struct CoachXYChartView: View {
    let chart: CoachXYChart
    var body: some View {
        VStack(alignment: .leading) {
            if !chart.title.isEmpty { Text(chart.title).font(.headline) }
            if !chart.yLabel.isEmpty { Text(chart.yLabel).font(.caption).foregroundStyle(.secondary) }
            Chart {
                ForEach(Array(chart.series.enumerated()), id: \.offset) { seriesIndex, series in
                    ForEach(Array(series.values.enumerated()), id: \.offset) { index, value in
                        if series.kind == "bar" {
                            BarMark(x: .value("Label", chart.labels[index]), yStart: .value("Base", chart.range?.lowerBound ?? defaultRange.lowerBound), yEnd: .value("Value", value)).position(by: .value("Series", seriesIndex)).foregroundStyle(by: .value("Series", seriesIndex))
                        } else {
                            LineMark(x: .value("Label", chart.labels[index]), y: .value("Value", value), series: .value("Series", seriesIndex)).foregroundStyle(by: .value("Series", seriesIndex))
                            PointMark(x: .value("Label", chart.labels[index]), y: .value("Value", value)).foregroundStyle(by: .value("Series", seriesIndex))
                        }
                    }
                }
            }.chartYScale(domain: chart.range ?? defaultRange).chartLegend(.hidden)
        }.accessibilityElement(children: .ignore).accessibilityLabel(chart.accessibility)
    }
    private var defaultRange: ClosedRange<Double> {
        let values = chart.series.flatMap(\.values); let lo = min(values.min() ?? 0, 0); let hi = values.max() ?? 1
        return lo...(hi > lo ? hi : lo + 1)
    }
}
