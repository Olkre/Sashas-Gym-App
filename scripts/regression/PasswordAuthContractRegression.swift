import Foundation

@main
struct PasswordAuthContractRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("convex/auth.ts")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read auth.ts\n", stderr)
            exit(1)
        }

        guard source.contains("password.length < 8") else {
            fputs("FAIL: backend password minimum must match the app\n", stderr)
            exit(1)
        }
        guard source.contains("params.displayName ?? params.name") else {
            fputs("FAIL: password signup must preserve the app's name parameter\n", stderr)
            exit(1)
        }

        print("Password auth contract regression passed.")
    }
}
