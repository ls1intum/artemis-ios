//
//  ProblemStatementService.swift
//  ArtemisKit
//
//  Created by Anian Schleyer on 07.04.26.
//

import Common
import Foundation
import SharedModels

protocol ProblemStatementService: Sendable {
    /// The results of the tests that the student may see. The server leaves out the hidden ones.
    func getTestResults(participationId: Int, resultId: Int) async -> DataState<[ProblemStatementTestResult]>
    func getRenderedProblemStatement(for markdown: String, testResults: [ProblemStatementTestResult], darkMode: Bool) async -> DataState<String>
}

enum ProblemStatementServiceFactory {
    static let shared: ProblemStatementService = ProblemStatementServiceImpl()
}
