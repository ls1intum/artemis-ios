//
//  MessagesMigrationPlan.swift
//  ArtemisKit
//

import Foundation
import SwiftData

/// Migrates the stored drafts and queued messages to the newest schema.
enum MessagesMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [migrateV1toV2]
    }

    /// A lightweight migration would give every queued row the same default id, so each row gets its own here.
    static let migrateV1toV2 = MigrationStage.custom(
        fromVersion: SchemaV1.self,
        toVersion: SchemaV2.self,
        willMigrate: nil,
        didMigrate: { context in
            for message in try context.fetch(FetchDescriptor<SchemaV2.ConversationOfflineMessage>()) where message.clientID == nil {
                message.clientID = UUID()
            }
            for answer in try context.fetch(FetchDescriptor<SchemaV2.MessageOfflineAnswer>()) where answer.clientID == nil {
                answer.clientID = UUID()
            }
            try context.save()
        })
}
