import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let path = root.appendingPathComponent("ios-legacy/SGym/Other/App/Views/AuthenticatedHomeView.swift")
guard let source = try? String(contentsOf: path, encoding: .utf8) else {
    fputs("FAIL: could not read AuthenticatedHomeView.swift\n", stderr)
    exit(1)
}

guard let restoreStart = source.range(of: ".task(id: \"\\(authToken ?? \"guest\")-\\(isRestoringSession)\")"),
      let restoreEnd = source[restoreStart.lowerBound...].range(of: ".task(id: user.bodyMapGender.rawValue)") else {
    fputs("FAIL: could not locate the active-session restore task\n", stderr)
    exit(1)
}

let restoreTask = source[restoreStart.lowerBound..<restoreEnd.lowerBound]
guard restoreTask.contains("let didRestoreSession = await viewModel.checkAndRestoreActiveSession(authToken: authToken)"),
      restoreTask.contains("guard !Task.isCancelled else { return }"),
      restoreTask.contains("if didRestoreSession, shouldPresentRestoredSession, selectedTab == .home"),
      restoreTask.range(of: "if didRestoreSession, shouldPresentRestoredSession, selectedTab == .home")!.lowerBound
          < restoreTask.range(of: "openCurrentSession()")!.lowerBound else {
    fputs("FAIL: automatic session restoration must present only while Home is selected\n", stderr)
    exit(1)
}

guard source.contains("ExerciseHomeViewModel.hasCachedLaunchSession(cacheUserID: user.id) ? .session : nil"),
      restoreTask.contains("!didAttemptLaunchRouting && !viewModel.hasFreshActiveSession"),
      source.contains("sessionStore.applyRestoredWorkout(viewModel.workoutExercises)"),
      source.contains(".id(viewModel.sessionReplacementGeneration)") else {
    fputs("FAIL: cache must route synchronously and reconciliation must preserve native pager state\n", stderr)
    exit(1)
}
print("Session restore presentation regression passed")
