import CryptoKit
import Foundation

package struct AgentNote: Codable, Sendable {
    package let summary: String
    package let detail: String?

    package init(summary: String, detail: String?) {
        self.summary = summary
        self.detail = detail
    }

    package var isValid: Bool { !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

package struct AgentDelivery: Codable {
    package let id: UUID
    package let sent: Date
    package let note: AgentNote
    package var deadline: Date { sent.addingTimeInterval(60) }

    package init(note: AgentNote, sent: Date = .now) {
        id = UUID()
        self.sent = sent
        self.note = note
    }

    package func playbackID(connection: UUID) -> String { "agent-\(connection.uuidString)-\(id.uuidString)" }
}

package struct PlaybackReceipt: Codable {
    package enum Status: String, Codable { case started, alreadyPlayed = "already_played" }
    package let id: String
    package let status: Status

    package init(id: String, status: Status) {
        self.id = id
        self.status = status
    }
}

package struct AgentReceiptResponse: Codable {
    package let receipt: Data
    package init(receipt: Data) { self.receipt = receipt }
}

package struct AgentErrorResponse: Codable {
    package let error: AgentDeliveryError
    package init(error: AgentDeliveryError) { self.error = error }
}

package enum AgentDeliveryError: String, Codable, LocalizedError {
    case invalidCredential = "invalid_agent_credential"
    case paused = "agent_notes_disabled"
    case triggerDisabled = "trigger_disabled"
    case tooLarge = "event_too_large"
    case invalidNote = "invalid_note"
    case expired = "note_expired"
    case invalidTime = "invalid_note_time"
    case playbackUnavailable = "playback_unavailable"
    case deliveryUnknown = "delivery_unknown"

    package var httpStatus: Int {
        switch self {
        case .invalidCredential: 401
        case .paused, .triggerDisabled: 403
        case .tooLarge: 413
        case .invalidNote, .expired, .invalidTime: 422
        case .playbackUnavailable, .deliveryUnknown: 503
        }
    }

    package var errorDescription: String? {
        switch self {
        case .invalidCredential: "This connection is no longer authorized. Reconnect it in Aves Daemon settings."
        case .paused: "Agent notes are paused in Aves Daemon settings."
        case .triggerDisabled: "Immediate display is off in Aves Daemon settings."
        case .tooLarge: "The note is too long. Shorten the summary or detail."
        case .invalidNote: "Provide a nonempty summary and optional text detail."
        case .expired: "The note expired before it could be accepted. Send a new note only if it is still timely."
        case .invalidTime: "The note has a future timestamp. Check the Mac's clock before trying again."
        case .playbackUnavailable: "Aves Daemon could not start playback. Try again when the app is ready."
        case .deliveryUnknown: "Delivery status is unknown. The note may already have appeared. Do not send it again automatically."
        }
    }
}

package struct AgentCredential: Codable {
    package enum Message: String { case note = "avesd.note.v1", receipt = "avesd.receipt.v1" }
    package let id: UUID
    package let port: UInt16
    private let key: Data

    package init(port: UInt16) {
        id = UUID()
        self.port = port
        key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    package func seal(_ data: Data, as message: Message) throws -> Data {
        try ChaChaPoly.seal(data, using: SymmetricKey(data: key), authenticating: Data(message.rawValue.utf8)).combined
    }

    package func open(_ data: Data, as message: Message) throws -> Data {
        try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: data), using: SymmetricKey(data: key),
                            authenticating: Data(message.rawValue.utf8))
    }
}
