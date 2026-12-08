import SharedModels

/// Wire format of a `solution-offer` `attributes` block, mirroring the server
/// `IrisSolutionOfferDTO`. Iris attaches it to an answer when it lets the
/// student decide how to go on with a solution request. Like a quiz, it stores
/// its own answer in `response`. Only the fields the client needs are decoded.
struct IrisSolutionOffer: Decodable, Hashable {
    static let type = "solution-offer"

    /// The context the offer was made in; a choice must be made in the same one.
    let chatMode: IrisChatMode?
    let entityId: Int?
    /// The buttons in order; the first one is the suggested choice.
    let choices: [IrisSolutionChoice]
    /// How the offer was answered or ended; `nil` while it is open.
    let response: IrisSolutionOfferResponse?

    private enum CodingKeys: String, CodingKey {
        case chatMode, entityId, choices, response
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        chatMode = try container.decodeIfPresent(IrisChatMode.self, forKey: .chatMode)
        entityId = try container.decodeIfPresent(Int.self, forKey: .entityId)
        // The server leaves an empty list out of the JSON.
        choices = try container.decodeIfPresent([IrisSolutionChoice].self, forKey: .choices) ?? []
        response = try container.decodeIfPresent(IrisSolutionOfferResponse.self, forKey: .response)
    }

    /// The choices the client knows, each once, so a newer server's choice never renders as a blank button.
    var knownChoices: [IrisSolutionChoice] {
        var seen = Set<IrisSolutionChoice>()
        return choices.filter { $0 != .unknown && seen.insert($0).inserted }
    }

    /// The button the student chose, if the offer was answered by one of its choices.
    var selectedChoice: IrisSolutionChoice? {
        guard let outcome = response?.outcome?.rawValue else { return nil }
        return knownChoices.first { $0.rawValue == outcome }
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

extension IrisSolutionChoice {
    /// Whether choosing it makes Iris answer. Declining the summary does not,
    /// so it needs no message of the rate limit and shows no loading indicator.
    var startsAnswer: Bool {
        switch self {
        case .tryMyself, .showSolution, .summarize:
            true
        case .skipSummary, .unknown:
            false
        }
    }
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
