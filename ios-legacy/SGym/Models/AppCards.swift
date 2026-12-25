import SwiftUI

let appCards: [AppCardItem] = [
    .init(
        icon: "figure.strengthtraining.traditional",
        title: "Bicep Curl (Cable Bayesian)",
        sets: [.init(reps: "12", weight: "30")],
        previousEntries: [
            .init(date: "Jun 21", daysAgo: "1 day ago", sets: [.init(reps: "11", weight: "30"), .init(reps: "10", weight: "35")]),
            .init(date: "Jun 18", daysAgo: "4 days ago", sets: [.init(reps: "12", weight: "25")]),
            .init(date: "Jun 15", daysAgo: "7 days ago", sets: [.init(reps: "11", weight: "21")])
        ],
        image: .pic
    ),
    .init(
        icon: "dumbbell.fill",
        title: "Single Dumbbell Preacher Curl",
        sets: [.init(reps: "18", weight: "45")],
        previousEntries: [
            .init(date: "Jun 20", daysAgo: "2 days ago", sets: [.init(reps: "16", weight: "45")]),
            .init(date: "Jun 16", daysAgo: "6 days ago", sets: [.init(reps: "14", weight: "45"), .init(reps: "18", weight: "40")]),
            .init(date: "Jun 12", daysAgo: "10 days ago", sets: [.init(reps: "15", weight: "40")])
        ],
        image: .pic
    ),
    .init(
        icon: "figure.strengthtraining.functional",
        title: "Bench Press",
        sets: [.init(reps: "8", weight: "185"), .init(reps: "6", weight: "195")],
        previousEntries: [
            .init(date: "Jun 19", daysAgo: "3 days ago", sets: [.init(reps: "8", weight: "180"), .init(reps: "6", weight: "190")]),
            .init(date: "Jun 15", daysAgo: "7 days ago", sets: [.init(reps: "10", weight: "175"), .init(reps: "7", weight: "185")]),
            .init(date: "Jun 11", daysAgo: "11 days ago", sets: [.init(reps: "8", weight: "170"), .init(reps: "6", weight: "180")])
        ],
        image: .pic
    ),
    .init(
        icon: "figure.core.training",
        title: "Deadlift",
        sets: [.init(reps: "5", weight: "315")],
        previousEntries: [
            .init(date: "Jun 17", daysAgo: "5 days ago", sets: [.init(reps: "5", weight: "305")]),
            .init(date: "Jun 12", daysAgo: "10 days ago", sets: [.init(reps: "4", weight: "315"), .init(reps: "6", weight: "295")]),
            .init(date: "Jun 8", daysAgo: "14 days ago", sets: [.init(reps: "5", weight: "285")])
        ],
        image: .pic
    ),
    .init(
        icon: "figure.cross.training",
        title: "Overhead Press",
        sets: [.init(reps: "6", weight: "115")],
        previousEntries: [
            .init(date: "Jun 18", daysAgo: "4 days ago", sets: [.init(reps: "6", weight: "110")]),
            .init(date: "Jun 14", daysAgo: "8 days ago", sets: [.init(reps: "8", weight: "105")]),
            .init(date: "Jun 10", daysAgo: "12 days ago", sets: [.init(reps: "7", weight: "100")])
        ],
        image: .pic
    ),
    .init(
        icon: "figure.run",
        title: "Barbell Row",
        sets: [.init(reps: "10", weight: "135")],
        previousEntries: [
            .init(date: "Jun 21", daysAgo: "1 day ago", sets: [.init(reps: "12", weight: "120"), .init(reps: "10", weight: "135")]),
            .init(date: "Jun 17", daysAgo: "5 days ago", sets: [.init(reps: "12", weight: "115"), .init(reps: "8", weight: "135")]),
            .init(date: "Jun 13", daysAgo: "9 days ago", sets: [.init(reps: "10", weight: "115")])
        ],
        image: .pic
    ),
]
