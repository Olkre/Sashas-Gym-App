import SwiftUI

struct MCPUsage: Decodable {
    struct Client: Decodable, Identifiable {
        let name: String
        let count: Int
        var id: String { name }

        /// Token labels as people know them: "ChatGPT MCP" is ChatGPT, and the default label is a token made by hand.
        var title: String {
            if name == "MCP connection" { return AppLanguage.text("Personal token") }
            return name.hasSuffix(" MCP") ? String(name.dropLast(4)) : name
        }
    }
    struct Tool: Decodable, Identifiable {
        let name, title: String
        let count: Int
        var id: String { name }
    }
    let total, last7Days, last30Days: Int
    let since, lastUsedAt: Double
    let clients: [Client]
    let tools: [Tool]
}

/// How many MCP tool calls reached the signed-in account. Counting began when the server
/// started recording, so the total always names its start date.
struct MCPUsageSection: View {
    let state: MCPUsage.LoadState

    var body: some View {
        if case .loaded(let usage) = state {
            Section(AppLanguage.text("Usage")) {
                Group {
                    if let usage { summary(usage) } else {
                        Text(AppLanguage.text("No requests yet. Tool calls from connected apps will be counted here."))
                            .foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder private func summary(_ usage: MCPUsage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(usage.total.formatted(.number.locale(AppLanguage.locale)))
                    .font(.system(size: 42, weight: .bold, design: .rounded)).monospacedDigit()
                Text(AppLanguage.countUnit(usage.total, english: ("request", "requests"), ukrainian: ("запит", "запити", "запитів")))
                    .font(.headline).foregroundStyle(.secondary)
            }
            Text(String(format: AppLanguage.text("Since %@ · last used %@"), date(usage.since).formatted(.dateTime.month(.abbreviated).day().locale(AppLanguage.locale)),
                        date(usage.lastUsedAt).formatted(.relative(presentation: .named).locale(AppLanguage.locale))))
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        MCPUsageRow(title: String(format: AppLanguage.text("Last %d days"), 7), count: usage.last7Days)
        MCPUsageRow(title: String(format: AppLanguage.text("Last %d days"), 30), count: usage.last30Days)
        if !usage.tools.isEmpty {
            NavigationLink(AppLanguage.text("By app and tool")) { MCPUsageBreakdown(usage: usage) }
        }
    }

    private func date(_ milliseconds: Double) -> Date { Date(timeIntervalSince1970: milliseconds / 1000) }
}

private struct MCPUsageBreakdown: View {
    let usage: MCPUsage

    var body: some View {
        List {
            Section(AppLanguage.text("Apps")) {
                ForEach(usage.clients) { MCPUsageRow(title: $0.title, count: $0.count) }.listRowBackground(Color.clear)
            }
            Section(AppLanguage.text("Tools")) {
                ForEach(usage.tools) { MCPUsageRow(title: $0.title, count: $0.count) }.listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: Theme.pageBackground))
        .navigationTitle(String(format: AppLanguage.text("Last %d days"), 30))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MCPUsageRow: View {
    let title: String
    let count: Int
    var body: some View {
        LabeledContent(title) { Text(count.formatted(.number.locale(AppLanguage.locale))).monospacedDigit() }
    }
}

extension MCPUsage {
    /// `loaded(nil)` means nothing has been counted yet; `unavailable` hides the section.
    enum LoadState { case unavailable, loaded(MCPUsage?) }

    /// A server without the counter leaves the section out instead of showing a made-up zero.
    @MainActor static func load(from store: GymStore) async -> LoadState {
        if let demo { return .loaded(demo) }
        do { return .loaded(try await store.featureQuery("mcpUsage:mine") as MCPUsage?) }
        catch { return .unavailable }
    }

    /// DEBUG `-FastGymMCPUsageDemo`: sample numbers for checking the layout.
    private static var demo: MCPUsage? {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-FastGymMCPUsageDemo") else { return nil }
        let now = Date().timeIntervalSince1970 * 1000
        return MCPUsage(
            total: 1284, last7Days: 96, last30Days: 412, since: now - 60 * 86_400_000, lastUsedAt: now - 7_200_000,
            clients: [.init(name: "Claude", count: 301), .init(name: "ChatGPT MCP", count: 98), .init(name: "MCP connection", count: 13)],
            tools: [("Recent sessions", 120), ("Session details", 92), ("Add set", 77), ("Body map", 54), ("Who am I", 41), ("Plan workout", 28)]
                .map { .init(name: $0.0, title: $0.0, count: $0.1) })
        #else
        return nil
        #endif
    }
}
