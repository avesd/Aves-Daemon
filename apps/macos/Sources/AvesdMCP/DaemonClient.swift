import AvesdEnvironment
import Foundation

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct DaemonClient {
    let connectionFile: URL
    private let session: URLSession

    init(connectionFile: URL) {
        self.connectionFile = connectionFile
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForResource = 5
        session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func show(_ note: AgentNote) async throws -> String {
        try Task.checkCancellation()
        guard let data = try? Data(contentsOf: connectionFile),
              let credential = try? JSONDecoder().decode(AgentCredential.self, from: data),
              credential.port > 0 else {
            throw Failure(message: "This connection is unavailable. Reconnect the client in Aves Daemon settings.")
        }
        let url = URL(string: "http://127.0.0.1:\(credential.port)/v1/agent/notes")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpMethod = "POST"
        let delivery = AgentDelivery(note: note)
        request.httpBody = try credential.seal(JSONEncoder().encode(delivery), as: .note)
        request.setValue("Avesd-Agent \(credential.id.uuidString)", forHTTPHeaderField: "Authorization")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let expectedID = delivery.playbackID(connection: credential.id)
        let status: PlaybackReceipt.Status
        do {
            status = try await transmit(request, credential: credential, expectedID: expectedID)
        } catch AgentDeliveryError.deliveryUnknown {
            try Task.checkCancellation()
            guard Date.now < delivery.deadline else { throw AgentDeliveryError.deliveryUnknown }
            do {
                status = try await transmit(request, credential: credential, expectedID: expectedID)
            } catch {
                try Task.checkCancellation()
                throw AgentDeliveryError.deliveryUnknown
            }
        }
        switch status {
        case .started: return "Aves Daemon accepted the note for display."
        case .alreadyPlayed: return "Aves Daemon already accepted this note for display."
        }
    }

    private func transmit(_ request: URLRequest, credential: AgentCredential, expectedID: String) async throws -> PlaybackReceipt.Status {
        let reply: (URLSession.AsyncBytes, URLResponse)
        do { reply = try await session.bytes(for: request) }
        catch let error as URLError where error.code == .cannotConnectToHost {
            throw Failure(message: "Open Aves Daemon and enable its local server in Settings → Data sources.")
        } catch {
            try Task.checkCancellation()
            throw AgentDeliveryError.deliveryUnknown
        }
        var responseBody = Data()
        do {
            for try await byte in reply.0 {
                guard responseBody.count < 4096 else {
                    reply.0.task.cancel()
                    throw AgentDeliveryError.deliveryUnknown
                }
                responseBody.append(byte)
            }
        } catch {
            try Task.checkCancellation()
            throw AgentDeliveryError.deliveryUnknown
        }
        let code = (reply.1 as? HTTPURLResponse)?.statusCode
        let decoder = JSONDecoder()
        if code != 200 {
            if let rejection = try? decoder.decode(AgentErrorResponse.self, from: responseBody), rejection.error.httpStatus == code {
                throw rejection.error
            }
            throw AgentDeliveryError.deliveryUnknown
        }
        guard let envelope = try? decoder.decode(AgentReceiptResponse.self, from: responseBody),
              let plain = try? credential.open(envelope.receipt, as: .receipt),
              let receipt = try? decoder.decode(PlaybackReceipt.self, from: plain), receipt.id == expectedID else {
            throw AgentDeliveryError.deliveryUnknown
        }
        return receipt.status
    }
}
