import SwiftUI
import UIKit

private struct MCPAccessToken: Decodable, Identifiable {
    let id: String
    let label: String
    let createdAt: Double
    let expiresAt: Double

    private enum CodingKeys: String, CodingKey {
        case id = "_id"
        case label, createdAt, expiresAt
    }
}

private struct CreatedMCPAccessToken: Decodable {
    let tokenId: String
    let token: String
    let expiresAt: Double
}

struct MCPAccessView: View {
    let authToken: String?
    let refreshAuthToken: () async -> String?

    @State private var tokens: [MCPAccessToken] = []
    @State private var newlyCreatedToken: String?
    @State private var isLoading = false
    @State private var errorMessage: String?
    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    var body: some View {
        Form {
            Section {
                Text("Create a personal access token to connect Sasha’s Gym to an MCP client such as Gemini, Cursor, or Claude.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button {
                    Task { await createToken() }
                } label: {
                    HStack {
                        Text("Create MCP access token")
                        Spacer()
                        if isLoading { ProgressView() }
                    }
                }
                .disabled(isLoading)
            }

            if let newlyCreatedToken {
                Section("Copy this token now") {
                    Text(newlyCreatedToken)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Button("Copy token") {
                        UIPasteboard.general.string = newlyCreatedToken
                    }
                    Text("For security, the token will not be shown again after leaving this screen. Treat it like a password.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            Section("Active tokens") {
                if tokens.isEmpty {
                    Text("No active MCP tokens")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(tokens) { token in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(token.label)
                                Text("Expires (Date(timeIntervalSince1970: token.expiresAt / 1000), style: .date)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Revoke", role: .destructive) {
                                Task { await revoke(token) }
                            }
                            .font(.caption)
                        }
                    }
                }
            }
        }
        .navigationTitle("MCP connections")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadTokens() }
        .alert("MCP connection error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "Please try again.")
        }
    }

    private func currentAuthToken() async -> String? {
        await refreshAuthToken() ?? authToken
    }

    private func loadTokens() async {
        guard let token = await currentAuthToken() else { return }
        do {
            tokens = try await client.query(path: "mcp:listAccessTokens", args: EmptyConvexArgs(), authToken: token, as: [MCPAccessToken].self)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createToken() async {
        guard let token = await currentAuthToken() else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let created = try await client.mutation(path: "mcp:createAccessToken", args: EmptyConvexArgs(), authToken: token, as: CreatedMCPAccessToken.self)
            newlyCreatedToken = created.token
            await loadTokens()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func revoke(_ accessToken: MCPAccessToken) async {
        guard let token = await currentAuthToken() else { return }
        do {
            try await client.mutation(path: "mcp:revokeAccessToken", args: ["tokenId": accessToken.id], authToken: token)
            await loadTokens()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct EmptyConvexArgs: Encodable {}
