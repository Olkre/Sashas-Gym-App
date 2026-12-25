//
//  ContentView.swift
//  SGym
//
//  Created by Balaji Venkatesh on 07/04/26.
//

import SwiftUI

struct ContentView: View {
    @Namespace private var exerciseNamespace
    @StateObject private var sessionStore = WorkoutSessionStore()

    var body: some View {
        CurrentSessionView(
            sessionStore: sessionStore,
            namespace: exerciseNamespace
        )
    }
}

#Preview {
    ContentView()
}
