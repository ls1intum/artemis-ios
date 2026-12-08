//
//  IrisSolutionOffer.swift
//  ArtemisKit
//

import SharedModels

/// Wire format of a `solution-offer` `attributes` block, mirroring the server
/// `IrisSolutionOfferDTO`. Iris attaches it to an answer when it lets the
/// student decide how to go on with a solution request. Like a quiz, it stores
/// its own answer in `response`. Only the fields the client needs are decoded.
struct IrisSolutionOffer: Decodable, Hashable {
    static let type = "solution-offer"

    /// The buttons in order; the first one is the suggested choice.
    let choices: [IrisSolutionChoice]
    /// How the offer was answered or ended; `nil` while it is open.
    let response: IrisSolutionOfferResponse?

    /// The choices the client knows, so a newer server's choice never renders as a blank button.
    var knownChoices: [IrisSolutionChoice] {
        choices.filter { $0 != .unknown }
    }

    /// The button the student chose, if the offer was answered by one of its choices.
    var selectedChoice: IrisSolutionChoice? {
        guard let outcome = response?.outcome?.rawValue else { return nil }
        return knownChoices.first { $0.rawValue == outcome }
    }

    /// True after a click that starts an answer of Iris which has not arrived yet.
    var isAwaitingAnswer: Bool {
        guard let response, response.via == .click, response.answerMessageId == nil else { return false }
        return response.outcome != .skipSummary
    }
}

/// Mirrors the server `IrisSolutionOfferResponseDTO`.
struct IrisSolutionOfferResponse: Decodable, Hashable {
    let via: IrisSolutionResponseVia
    let outcome: IrisSolutionOutcome?
    let answerMessageId: Int?
}

/// A button of a solution offer. Mirrors the server `IrisSolutionChoice`.
enum IrisSolutionChoice: String, ConstantsEnum {
    case tryMyself = "TRY_MYSELF"
    case showSolution = "SHOW_SOLUTION"
    case summarize = "SUMMARIZE"
    case skipSummary = "SKIP_SUMMARY"
    case unknown
}

/// How a solution offer ended. Mirrors the server `IrisSolutionOutcome`.
enum IrisSolutionOutcome: String, ConstantsEnum {
    case tryMyself = "TRY_MYSELF"
    case showSolution = "SHOW_SOLUTION"
    case summarize = "SUMMARIZE"
    case skipSummary = "SKIP_SUMMARY"
    case unrelated = "UNRELATED"
    case unclassified = "UNCLASSIFIED"
    case closed = "CLOSED"
    case unknown
}

/// How a solution offer was answered. Mirrors the server `IrisSolutionResponseVia`.
enum IrisSolutionResponseVia: String, ConstantsEnum {
    case click = "CLICK"
    case text = "TEXT"
    case contextSwitch = "CONTEXT_SWITCH"
    case sessionSwitch = "SESSION_SWITCH"
    case unknown
}
