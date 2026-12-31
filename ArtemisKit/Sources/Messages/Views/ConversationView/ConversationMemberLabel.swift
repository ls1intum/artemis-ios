import DesignLibrary
import SharedModels
import SwiftUI

/// The name of a member with the roles in the course and in the conversation. The chips move below the name when they do
/// not fit next to it.
struct ConversationMemberLabel: View {
    let member: ConversationUser
    let name: String
    let isSignedInUser: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(name)
                Spacer()
                chips
            }
            VStack(alignment: .leading) {
                Text(name)
                HStack { chips }
            }
            VStack(alignment: .leading) {
                Text(name)
                chips
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var chips: some View {
        if let role = member.courseRole {
            RoleChip(role: role)
        }
        if member.isChannelModerator == true {
            Chip(text: String(localized: .moderatorLabel), backgroundColor: .Artemis.badgeSuccessColor, horizontalPadding: .m, verticalPadding: .s)
        }
        if isSignedInUser {
            Chip(text: String(localized: .youLabel), backgroundColor: .Artemis.artemisBlue, horizontalPadding: .m, verticalPadding: .s)
        }
    }
}

extension ConversationUser {
    /// The highest role in the course. Editors are shown as tutors, as in the messages.
    var courseRole: UserRole? {
        if isInstructor == true {
            .instructor
        } else if isEditor == true || isTeachingAssistant == true {
            .tutor
        } else if isStudent == true {
            .user
        } else {
            nil
        }
    }
}
