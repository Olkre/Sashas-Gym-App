import CryptoKit
import Foundation

/// A durable outbox. Local state and its writes are checkpointed together before
/// the UI acknowledges an edit. Tokens never enter this file.
final class WorkoutJournal {
    struct Write: Codable, Identifiable {
        var id = UUID()
        var path: String
        var arguments: Data
        var localID: String?
        var resultKey: String?

        init(_ path: String, _ args: [String: Any], localID: String? = nil, resultKey: String? = nil) throws {
            self.path = path
            arguments = try JSONSerialization.data(withJSONObject: args, options: [.sortedKeys])
            self.localID = localID
            self.resultKey = resultKey
        }

        /// Match the same ID positions as `resolved`; free text and clientSetId
        /// are not references to a server row.
        func references(any ids: Set<String>) throws -> Bool {
            func contains(_ value: Any, key: String) -> Bool {
                if let string = value as? String, key != "clientSetId", key.hasSuffix("Id"), ids.contains(string) { return true }
                if let object = value as? [String: Any] { return object.contains { contains($0.value, key: $0.key) } }
                if let array = value as? [Any] { return array.contains { contains($0, key: key) } }
                return false
            }
            return contains(try JSONSerialization.jsonObject(with: arguments), key: "")
        }

        func resolved(using links: [String: String]) throws -> [String: Any] {
            func resolve(_ value: Any, key: String) throws -> Any {
                if let string = value as? String, key != "clientSetId", string.hasPrefix("local-"), key.hasSuffix("Id") {
                    guard let remote = links[string] else { throw ConvexError(message: "Waiting for an earlier workout change to sync.") }
                    return remote
                }
                if let object = value as? [String: Any] { return try object.mapValuesWithKeys { try resolve($1, key: $0) } }
                if let array = value as? [Any] { return try array.map { try resolve($0, key: key) } }
                return value
            }
            guard let args = try JSONSerialization.jsonObject(with: arguments) as? [String: Any] else {
                throw ConvexError(message: "Couldn’t read this saved workout change.")
            }
            return try args.mapValuesWithKeys { try resolve($1, key: $0) }
        }
    }

    struct State: Codable {
        var session: WorkoutSession?
        var writes: [Write] = []
        var links: [String: String] = [:]
        var catalog: [CatalogExercise]? = nil
        var plannedSuggestions: [String: [SuggestedSet]]? = nil
        /// New journals reference an immutable catalog; `catalog` reads older inline copies.
        var catalogFile: String? = nil
    }

    let directory: URL
    private var savedCatalog: (account: String, rows: [CatalogExercise], file: String)?
    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FastGym/WorkoutJournal", isDirectory: true)
    }
    private func url(_ account: String) -> URL {
        let hash = SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(hash).json")
    }
    func load(account: String) throws -> State? {
        let path = url(account)
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        var state = try JSONDecoder().decode(State.self, from: Data(contentsOf: path))
        if let file = state.catalogFile {
            state.catalog = try JSONDecoder().decode([CatalogExercise].self, from: Data(contentsOf: directory.appendingPathComponent(file)))
            if let rows = state.catalog { savedCatalog = (account, rows, file) }
        }
        return state
    }
    func save(_ state: State, account: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var checkpoint = state
        let cached = savedCatalog.flatMap { $0.account == account ? $0 : nil }
        let previousFile = cached?.file ?? (try? JSONDecoder().decode(State.self, from: Data(contentsOf: url(account))))?.catalogFile
        var nextCatalog = cached
        if let rows = state.catalog {
            if let cached, cached.rows == rows {
                checkpoint.catalogFile = cached.file
            } else {
                let data = try JSONEncoder().encode(rows)
                let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                let file = "\(url(account).deletingPathExtension().lastPathComponent)-catalog-\(hash).json"
                // Publish the immutable catalog first. A crash before the checkpoint
                // replaces the journal leaves its old catalog and outbox intact.
                try data.write(to: directory.appendingPathComponent(file), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                checkpoint.catalogFile = file
                nextCatalog = (account, rows, file)
            }
            checkpoint.catalog = nil
        } else {
            nextCatalog = nil
        }
        do {
            try JSONEncoder().encode(checkpoint).write(to: url(account), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            if let file = checkpoint.catalogFile, file != previousFile {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(file))
            }
            throw error
        }
        savedCatalog = nextCatalog
        if let previousFile, previousFile != checkpoint.catalogFile {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(previousFile))
        }
    }
}

private extension Dictionary where Key == String, Value == Any {
    func mapValuesWithKeys(_ transform: (String, Any) throws -> Any) rethrows -> [String: Any] {
        try Dictionary(uniqueKeysWithValues: map { (key, value) in (key, try transform(key, value)) })
    }
}

/// Mutations in the outbox either acknowledge a write or assign one server id.
struct WorkoutWriteResult: Decodable {
    var ids: [String: String] = [:]
    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: Key.self) else { return }
        for name in ["_id", "sessionExerciseId", "setId"] {
            if let value = try? container.decode(String.self, forKey: Key(stringValue: name)!) { ids[name] = value }
        }
    }
    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }
}
