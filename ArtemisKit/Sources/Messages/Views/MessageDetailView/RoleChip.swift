//
//  RoleChip.swift
//  ArtemisKit
//

import DesignLibrary
import SharedModels
import SwiftUI

/// The role of a person in the course with a symbol, so that the roles differ in more than their color.
struct RoleChip: View {
    let role: UserRole

    var body: some View {
        HStack(spacing: .s) {
            Image(systemName: role.symbolName)
                .accessibilityHidden(true)
            Text(role.displayName)
                .lineLimit(1)
        }
        .bold()
        .foregroundStyle(.white)
        .padding(.horizontal, .m)
        .padding(.vertical, .s)
        .background(role.badgeColor, in: .rect(cornerRadius: .m))
    }
}

extension UserRole {
    var symbolName: String {
        switch self {
        case .instructor: "graduationcap.fill"
        case .tutor: "person.2.fill"
        case .user: "person.fill"
        }
    }
}
