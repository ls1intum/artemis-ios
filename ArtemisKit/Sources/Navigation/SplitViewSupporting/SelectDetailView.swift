//
//  SelectDetailView.swift
//
//
//  Created by Anian Schleyer on 04.09.24.
//

import SwiftUI

public struct SelectDetailView: View {
    @Environment(NavigationController.self) var navController

    @State private var animation = true

    public init() {}

    public var body: some View {
        VStack {
            ZStack {
                Image(systemName: "arrow.backward")
                    .offset(x: animation ? 0 : -6)
            }
            .animation(.spring(.bouncy(extraBounce: 0.4)), value: animation)
            .padding(10)
            .font(.title2)
            .background {
                Circle()
                    .strokeBorder(style: .init())
            }
            .foregroundStyle(.secondary)

            Text(selectionText)
        }
        .onChange(of: animation, initial: true) { _, newValue in
            let delay: Duration = newValue ? .seconds(3) : .milliseconds(250)
            Task {
                // The pulse alternates for as long as the view exists.
                guard (try? await Task.sleep(for: delay)) != nil else { return }
                animation.toggle()
            }
        }
    }

    var selectionText: String {
        return switch navController.courseTab {
        case .exercise:
            String(localized: .selectExercise)
        case .lecture:
            String(localized: .selectLecture)
        case .communication:
            String(localized: .selectConversation)
        case .faq:
            String(localized: .selectFaq)
        case .search:
            String(localized: .searchTitle)
        case .iris:
            String(localized: .selectConversation)
        }
    }
}
