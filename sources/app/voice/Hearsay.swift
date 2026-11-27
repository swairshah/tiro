import Foundation
import os

/// While a note is being taken, Hearsay's own key (hold Right Option) talks into it, wherever you're
/// reading, instead of typing at the cursor. Tiro holds Hearsay's dictation route for as long as
/// the note is open; once it's kept or let go, Hearsay pastes at the cursor again.
///
/// The route is one long `POST /v1/route` answered with server-sent events. Keeping it open holds
/// the route and closing it gives it back, so if Tiro goes away Hearsay simply pastes as before.
/// What Tiro shows while it's being talked to.
enum Hearing: Equatable { case listening, writing }

@MainActor
final class HearsayLink {
    enum Event {
        case listening
        case writing
        case heard(String)
        /// Nothing came of it: a slip of the key, or Hearsay couldn't make it out.
        case missed(String?)
    }

    var onEvent: ((Event) -> Void)?
    /// Something was said that hasn't arrived yet.
    private(set) var isBusy = false
    private var task: Task<Void, Never>?
    /// Let go of the route as soon as nothing's on its way.
    private var releasing = false
    private var releaseDeadline: Task<Void, Never>?

    private static let log = Logger(subsystem: "com.swair.tiro", category: "hearsay")
    /// How long a note that's done waits for words still being written down.
    private static let lastWords: Duration = .seconds(30)
    private static let retry: Duration = .seconds(4)
    /// Hearsay pings the route every 15 seconds, so a quiet minute means it's gone.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 60 * 60 * 24 * 7
        return URLSession(configuration: configuration)
    }()

    static var discovery: URL {
        if let path = ProcessInfo.processInfo.environment["TIRO_HEARSAY"] { return URL(fileURLWithPath: path) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Hearsay/local-api.json")
    }

    /// Hearsay's dictation comes here from now on.
    func hold() {
        releasing = false
        releaseDeadline?.cancel()
        releaseDeadline = nil
        guard task == nil, Preferences.shared.dictateWithHearsay else { return }
        task = Task { [weak self] in await self?.run() }
    }

    /// Give the route back, once whatever's being said has arrived.
    func release() {
        guard task != nil else { return }
        guard isBusy else { return close() }
        releasing = true
        releaseDeadline = Task { [weak self] in
            try? await Task.sleep(for: Self.lastWords)
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    private func close() {
        task?.cancel()
        task = nil
        releaseDeadline?.cancel()
        releaseDeadline = nil
        releasing = false
        if isBusy {
            isBusy = false
            onEvent?(.missed(nil))
        }
    }

    // MARK: - The route

    private enum Ending { case retry, giveUp }

    private func run() async {
        while !Task.isCancelled {
            let ending = await connect()
            guard !Task.isCancelled, ending == .retry else { break }
            if isBusy {
                isBusy = false
                onEvent?(.missed(nil))
            }
            // Hearsay isn't running yet, restarted, or someone else has the route for now.
            try? await Task.sleep(for: Self.retry)
        }
    }

    private func connect() async -> Ending {
        guard let data = try? Data(contentsOf: Self.discovery),
              let info = try? JSONDecoder().decode(Discovery.self, from: data),
              let url = URL(string: "http://\(info.host):\(info.port)/v1/route") else { return .retry }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["caller": "tiro", "label": "note in progress"])
        do {
            let (bytes, response) = try await Self.session.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            // A Hearsay from before routes: nothing to hold, so its key pastes as it always has.
            if status == 404 {
                Self.log.info("Hearsay doesn't take routes yet")
                return .giveUp
            }
            guard status == 200 else { return .retry }
            Self.log.info("holding Hearsay's dictation")
            var event = ""
            for try await line in bytes.lines {
                if line.hasPrefix("event: ") {
                    event = String(line.dropFirst(7))
                } else if line.hasPrefix("data: ") {
                    received(event, Data(line.dropFirst(6).utf8))
                }
            }
            return .retry
        } catch {
            return .retry
        }
    }

    private func received(_ event: String, _ data: Data) {
        guard let message = try? JSONDecoder().decode(Message.self, from: data) else { return }
        switch (event, message.state, message.status) {
        case ("state", "recording", _):
            isBusy = true
            onEvent?(.listening)
        case ("state", "transcribing", _):
            isBusy = true
            onEvent?(.writing)
        case ("result", _, "completed"):
            isBusy = false
            let words = message.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            onEvent?(words.isEmpty ? .missed(nil) : .heard(words))
        case ("result", _, _), ("error", _, _):
            isBusy = false
            onEvent?(.missed(message.error))
        default:
            return
        }
        if releasing, !isBusy { close() }
    }

    private struct Discovery: Decodable {
        let host: String
        let port: Int
    }

    private struct Message: Decodable {
        let state: String?
        let status: String?
        let text: String?
        let error: String?
    }
}
