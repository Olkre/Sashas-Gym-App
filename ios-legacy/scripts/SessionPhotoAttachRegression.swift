import Foundation

@main
struct SessionPhotoAttachRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let schemaPath = root.appendingPathComponent("convex/schema.ts")
        let sessionsPath = root.appendingPathComponent("convex/sessions.ts")
        let homePath = root.appendingPathComponent("convex/home.ts")
        let usersPath = root.appendingPathComponent("convex/users.ts")
        let modelsPath = root.appendingPathComponent("ios-legacy/SGym/Other/Workout/RecentSessionModels.swift")
        let compressorPath = root.appendingPathComponent("ios-legacy/SGym/Other/Utilities/SessionImageCompressor.swift")
        let previousPath = root.appendingPathComponent("ios-legacy/SGym/Other/App/Views/PreviousSessionCurrentView.swift")
        let headerPath = root.appendingPathComponent("ios-legacy/SGym/Features/CurrentSession/Views/CurrentSessionHeaderSection.swift")

        guard let schema = try? String(contentsOf: schemaPath, encoding: .utf8),
              let sessions = try? String(contentsOf: sessionsPath, encoding: .utf8),
              let home = try? String(contentsOf: homePath, encoding: .utf8),
              let users = try? String(contentsOf: usersPath, encoding: .utf8),
              let models = try? String(contentsOf: modelsPath, encoding: .utf8),
              let compressor = try? String(contentsOf: compressorPath, encoding: .utf8),
              let previous = try? String(contentsOf: previousPath, encoding: .utf8),
              let header = try? String(contentsOf: headerPath, encoding: .utf8) else {
            fputs("FAIL: could not read session photo sources\n", stderr)
            exit(1)
        }

        let requirements: [(String, String, String)] = [
            (schema, "imageStorageId: v.optional(v.id(\"_storage\"))", "gymSessions must store an optional image"),
            (sessions, "export const generateSessionImageUploadUrl = mutation", "must expose a session image upload URL mutation"),
            (sessions, "export const saveSessionImage = mutation", "must expose a save session image mutation"),
            (sessions, "export const removeSessionImage = mutation", "must expose a remove session image mutation"),
            (sessions, "await ctx.storage.delete(session.imageStorageId)", "deleting a session must free its photo"),
            (home, "imageUrl,", "recent sessions must return imageUrl"),
            (users, "if (session.imageStorageId)", "account deletion must free session photos"),
            (models, "let imageUrl: String?", "RecentSession must decode imageUrl"),
            (models, "func withImageUrl", "RecentSession must support local image updates"),
            (compressor, "static let maxPixelSide: CGFloat = 1_280", "session photos must be resized before upload"),
            (compressor, "static let jpegQuality: CGFloat = 0.72", "session photos must be JPEG-compressed before upload"),
            (previous, "SessionImageCompressor.jpegData", "previous session UI must compress before uploading"),
            (previous, "sessions:generateSessionImageUploadUrl", "previous session UI must request an upload URL"),
            (previous, "sessions:saveSessionImage", "previous session UI must save the uploaded storage id"),
            (header, "Add session photo", "session header must offer photo attach"),
        ]

        for (source, requirement, message) in requirements where !source.contains(requirement) {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }

        print("Session photo attach regression passed.")
    }
}
