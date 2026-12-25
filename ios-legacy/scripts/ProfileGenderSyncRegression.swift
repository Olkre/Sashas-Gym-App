import Foundation

@main
struct ProfileGenderSyncRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("convex/users.ts")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read users.ts\n", stderr)
            exit(1)
        }

        guard source.contains("gender: profile?.gender ?? profile?.sex ?? null") else {
            fputs("FAIL: users:me must return the saved body-map gender\n", stderr)
            exit(1)
        }
        guard source.contains("gender: args.gender") && source.contains("sex: undefined") else {
            fputs("FAIL: profile updates must write the canonical gender field\n", stderr)
            exit(1)
        }

        print("Profile gender sync regression passed.")
    }
}
