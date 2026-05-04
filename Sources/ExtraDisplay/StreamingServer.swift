import Darwin
import Foundation

final class StreamingServer: @unchecked Sendable {
    private let inputInjector: InputEventInjector
    private let metadataProvider: () -> FrameMetadata?
    private let streamingConfigurationProvider: () -> StreamingConfiguration?
    private let inputEnabledProvider: () -> Bool
    private let viewerMetricsHandler: (ViewerMetrics) -> Void
    private let connectRequestHandler: (ViewerMetrics?) -> ReceiverConnectResponse
    private let receiverStatusProvider: () -> ReceiverConnectResponse
    private let port: UInt16
    private let queue = DispatchQueue(label: "extradisplay.server")
    private let clientQueue = DispatchQueue(label: "extradisplay.server.clients", attributes: .concurrent)
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private var sessionStore: SessionStateStore?

    private var listenSocket: Int32 = -1
    private var acceptSource: DispatchSourceRead?

    init(
        inputInjector: InputEventInjector,
        metadataProvider: @escaping () -> FrameMetadata?,
        streamingConfigurationProvider: @escaping () -> StreamingConfiguration?,
        inputEnabledProvider: @escaping () -> Bool,
        viewerMetricsHandler: @escaping (ViewerMetrics) -> Void,
        connectRequestHandler: @escaping (ViewerMetrics?) -> ReceiverConnectResponse,
        receiverStatusProvider: @escaping () -> ReceiverConnectResponse,
        port: UInt16
    ) {
        self.inputInjector = inputInjector
        self.metadataProvider = metadataProvider
        self.streamingConfigurationProvider = streamingConfigurationProvider
        self.inputEnabledProvider = inputEnabledProvider
        self.viewerMetricsHandler = viewerMetricsHandler
        self.connectRequestHandler = connectRequestHandler
        self.receiverStatusProvider = receiverStatusProvider
        self.port = port
    }

    func start() throws {
        guard listenSocket == -1 else { return }
        synchronizeSession()

        let socketFD = socket(AF_INET, SOCK_STREAM, 0)
        guard socketFD >= 0 else {
            throw SocketError.setupFailed("socket() failed")
        }

        var reuse: Int32 = 1
        guard setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            close(socketFD)
            throw SocketError.setupFailed("setsockopt(SO_REUSEADDR) failed")
        }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr = in_addr(s_addr: INADDR_ANY.bigEndian)

        let bindResult = withUnsafePointer(to: &address) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(socketFD, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        guard bindResult == 0 else {
            close(socketFD)
            throw SocketError.setupFailed("bind(0.0.0.0:\(port)) failed")
        }

        guard listen(socketFD, SOMAXCONN) == 0 else {
            close(socketFD)
            throw SocketError.setupFailed("listen() failed")
        }

        _ = fcntl(socketFD, F_SETFL, O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: socketFD, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptPendingConnections()
        }
        source.setCancelHandler {
            Darwin.close(socketFD)
        }

        listenSocket = socketFD
        acceptSource = source
        source.resume()
    }

    func refreshSession() {
        synchronizeSession()
    }

    func currentViewerOffer() -> SessionDescription? {
        queue.sync {
            synchronizeSession()
            return sessionStore?.currentOffer()
        }
    }

    func publishSenderAnswer(_ answer: SessionDescription) {
        queue.sync {
            synchronizeSession()
            sessionStore?.setAnswer(answer)
        }
    }

    func publishSenderCandidate(_ candidate: ICECandidate) {
        queue.sync {
            synchronizeSession()
            sessionStore?.appendCandidate(candidate, from: .sender)
        }
    }

    func takeViewerCandidates() -> [ICECandidate] {
        queue.sync {
            synchronizeSession()
            return sessionStore?.takeCandidates(for: .sender) ?? []
        }
    }

    func shutdown() {
        acceptSource?.cancel()
        acceptSource = nil
        listenSocket = -1
        sessionStore?.reset()
    }

    private func acceptPendingConnections() {
        while true {
            var address = sockaddr()
            var length: socklen_t = socklen_t(MemoryLayout<sockaddr>.size)
            let client = accept(listenSocket, &address, &length)

            if client < 0 {
                if errno == EWOULDBLOCK || errno == EAGAIN {
                    return
                }
                return
            }

            configureClientSocket(client)
            clientQueue.async { [weak self] in
                self?.handleClient(client)
            }
        }
    }

    private func configureClientSocket(_ client: Int32) {
        var noSigPipe: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var timeout = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    private func handleClient(_ client: Int32) {
        defer { Darwin.close(client) }
        synchronizeSession()

        guard let data = readHTTPRequest(from: client) else { return }

        guard let request = HTTPRequest(data: data) else {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Bad request".utf8), to: client)
            return
        }

        route(request: request, to: client)
    }

    private func readHTTPRequest(from client: Int32) -> Data? {
        var requestData = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)

        while requestData.count < 1_048_576 {
            let bytesRead = recv(client, &buffer, buffer.count, 0)
            guard bytesRead > 0 else {
                return requestData.isEmpty ? nil : requestData
            }

            requestData.append(buffer, count: Int(bytesRead))

            guard let headerEnd = requestData.headerEndIndex() else {
                continue
            }

            let expectedBodyLength = requestData.contentLength(upTo: headerEnd) ?? 0
            let currentBodyLength = requestData.count - headerEnd
            if currentBodyLength >= expectedBodyLength {
                return requestData
            }
        }

        return nil
    }

    private func route(request: HTTPRequest, to client: Int32) {
        switch (request.method, request.path) {
        case ("HEAD", "/"):
            send(status: "200 OK", headers: ["Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store"], body: Data(), to: client)
        case ("GET", "/"):
            sendHTML(TeslaPage.viewerHTML(configuration: streamingConfigurationProvider()), to: client)
        case ("POST", "/input/click"):
            handleInput(request: request, to: client)
        case ("POST", "/input/pointer"):
            handlePointerInput(request: request, to: client)
        case ("POST", "/input/scroll"):
            handleScrollInput(request: request, to: client)
        case ("POST", "/input/gesture"):
            handleGestureInput(request: request, to: client)
        case ("POST", "/api/viewer/metrics"):
            handleViewerMetrics(request: request, to: client)
        case ("POST", "/api/connect"):
            handleConnect(request: request, to: client)
        case ("GET", "/api/capture/status"):
            sendJSON(receiverStatusProvider(), to: client)
        case ("GET", "/api/config"):
            sendConfiguration(to: client)
        case ("POST", "/api/session/offer"):
            handleOffer(request: request, to: client)
        case ("GET", "/api/session/offer"):
            getOffer(to: client)
        case ("POST", "/api/session/answer"):
            handleAnswer(request: request, to: client)
        case ("GET", "/api/session/answer"):
            getAnswer(to: client)
        case ("POST", "/api/session/candidate"):
            handleCandidate(request: request, to: client)
        case ("GET", "/api/session/candidates"):
            getCandidates(request: request, to: client)
        default:
            send(status: "404 Not Found", headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data("Not found".utf8), to: client)
        }
    }

    private func synchronizeSession() {
        guard let configuration = streamingConfigurationProvider() else {
            sessionStore = nil
            return
        }

        if sessionStore?.sessionToken != configuration.sessionToken {
            sessionStore = SessionStateStore(sessionToken: configuration.sessionToken)
        }
    }

    private func sendHTML(_ html: String, to client: Int32) {
        send(
            status: "200 OK",
            headers: [
                "Content-Type": "text/html; charset=utf-8",
                "Cache-Control": "no-store"
            ],
            body: Data(html.utf8),
            to: client
        )
    }

    private func handleInput(request: HTTPRequest, to client: Int32) {
        guard inputEnabledProvider(), let metadata = metadataProvider() else {
            send(status: "403 Forbidden", headers: ["Content-Type": "text/plain"], body: Data("Input disabled".utf8), to: client)
            return
        }

        do {
            let payload = try decoder.decode(InputPayload.self, from: request.body)
            inputInjector.injectClick(normalizedX: payload.x, normalizedY: payload.y, metadata: metadata)
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        } catch {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Bad input".utf8), to: client)
        }
    }

    private func handlePointerInput(request: HTTPRequest, to client: Int32) {
        guard inputEnabledProvider(), let metadata = metadataProvider() else {
            send(status: "403 Forbidden", headers: ["Content-Type": "text/plain"], body: Data("Input disabled".utf8), to: client)
            return
        }

        do {
            let payload = try decoder.decode(PointerInputPayload.self, from: request.body)
            inputInjector.injectPointer(phase: payload.phase, normalizedX: payload.x, normalizedY: payload.y, metadata: metadata)
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        } catch {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Bad input".utf8), to: client)
        }
    }

    private func handleScrollInput(request: HTTPRequest, to client: Int32) {
        guard inputEnabledProvider(), let metadata = metadataProvider() else {
            send(status: "403 Forbidden", headers: ["Content-Type": "text/plain"], body: Data("Input disabled".utf8), to: client)
            return
        }

        do {
            let payload = try decoder.decode(ScrollInputPayload.self, from: request.body)
            inputInjector.injectScroll(
                deltaX: payload.deltaX,
                deltaY: payload.deltaY,
                normalizedX: payload.x,
                normalizedY: payload.y,
                metadata: metadata
            )
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        } catch {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Bad input".utf8), to: client)
        }
    }

    private func handleGestureInput(request: HTTPRequest, to client: Int32) {
        guard inputEnabledProvider(), let metadata = metadataProvider() else {
            send(status: "403 Forbidden", headers: ["Content-Type": "text/plain"], body: Data("Input disabled".utf8), to: client)
            return
        }

        do {
            let payload = try decoder.decode(GestureInputPayload.self, from: request.body)
            inputInjector.injectGesture(
                action: payload.action,
                normalizedX: payload.x,
                normalizedY: payload.y,
                metadata: metadata
            )
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        } catch {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Bad input".utf8), to: client)
        }
    }

    private func handleViewerMetrics(request: HTTPRequest, to client: Int32) {
        do {
            let metrics = try decoder.decode(ViewerMetrics.self, from: request.body)
            viewerMetricsHandler(metrics)
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        } catch {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Bad viewer metrics".utf8), to: client)
        }
    }

    private func handleConnect(request: HTTPRequest, to client: Int32) {
        let payload = try? decoder.decode(ConnectPayload.self, from: request.body)
        sendJSON(connectRequestHandler(payload?.metrics), to: client)
    }

    private func sendConfiguration(to client: Int32) {
        guard let configuration = streamingConfigurationProvider() else {
            send(status: "500 Internal Server Error", headers: ["Content-Type": "text/plain"], body: Data("Missing config".utf8), to: client)
            return
        }

        let response = ConfigurationResponse(
            sessionToken: configuration.sessionToken,
            frameRate: configuration.frameRate,
            maxBitrateKbps: configuration.maxBitrateKbps
        )
        sendJSON(response, to: client)
    }

    private func handleOffer(request: HTTPRequest, to client: Int32) {
        guard let store = sessionStore else {
            send(status: "500 Internal Server Error", headers: ["Content-Type": "text/plain"], body: Data("Session unavailable".utf8), to: client)
            return
        }

        do {
            let payload = try decoder.decode(SessionEnvelope<SessionDescription>.self, from: request.body)
            store.setOffer(payload.payload, session: payload.session)
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        } catch {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Bad offer".utf8), to: client)
        }
    }

    private func getOffer(to client: Int32) {
        guard let store = sessionStore else {
            send(status: "500 Internal Server Error", headers: ["Content-Type": "text/plain"], body: Data("Session unavailable".utf8), to: client)
            return
        }

        if let offer = store.currentOffer() {
            sendJSON(SessionEnvelope(session: store.responseSessionToken(), payload: offer), to: client)
        } else {
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        }
    }

    private func handleAnswer(request: HTTPRequest, to client: Int32) {
        guard let store = sessionStore else {
            send(status: "500 Internal Server Error", headers: ["Content-Type": "text/plain"], body: Data("Session unavailable".utf8), to: client)
            return
        }

        do {
            let payload = try decoder.decode(SessionEnvelope<SessionDescription>.self, from: request.body)
            store.setAnswer(payload.payload)
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        } catch {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Bad answer".utf8), to: client)
        }
    }

    private func getAnswer(to client: Int32) {
        guard let store = sessionStore else {
            send(status: "500 Internal Server Error", headers: ["Content-Type": "text/plain"], body: Data("Session unavailable".utf8), to: client)
            return
        }

        if let answer = store.currentAnswer() {
            sendJSON(SessionEnvelope(session: store.responseSessionToken(), payload: answer), to: client)
        } else {
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        }
    }

    private func handleCandidate(request: HTTPRequest, to client: Int32) {
        guard let store = sessionStore else {
            send(status: "500 Internal Server Error", headers: ["Content-Type": "text/plain"], body: Data("Session unavailable".utf8), to: client)
            return
        }

        do {
            let payload = try decoder.decode(CandidateEnvelope.self, from: request.body)
            store.appendCandidate(payload.payload, from: payload.role)
            send(status: "204 No Content", headers: [:], body: Data(), to: client)
        } catch {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Bad candidate".utf8), to: client)
        }
    }

    private func getCandidates(request: HTTPRequest, to client: Int32) {
        guard let store = sessionStore else {
            send(status: "500 Internal Server Error", headers: ["Content-Type": "text/plain"], body: Data("Session unavailable".utf8), to: client)
            return
        }

        guard let roleValue = request.queryItems["role"], let role = SignalRole(rawValue: roleValue) else {
            send(status: "400 Bad Request", headers: ["Content-Type": "text/plain"], body: Data("Missing role".utf8), to: client)
            return
        }

        let candidates = store.takeCandidates(for: role)
        sendJSON(CandidatesResponse(candidates: candidates), to: client)
    }

    private func sendJSON<T: Encodable>(_ payload: T, to client: Int32) {
        do {
            let body = try encoder.encode(payload)
            send(status: "200 OK", headers: ["Content-Type": "application/json"], body: body, to: client)
        } catch {
            send(status: "500 Internal Server Error", headers: ["Content-Type": "text/plain"], body: Data("Encoding failed".utf8), to: client)
        }
    }

    private func send(status: String, headers: [String: String], body: Data, to client: Int32) {
        var response = Data("HTTP/1.1 \(status)\r\n".utf8)
        var mergedHeaders = headers
        mergedHeaders["Content-Length"] = "\(body.count)"
        if mergedHeaders["Connection"] == nil {
            mergedHeaders["Connection"] = "close"
        }

        for (key, value) in mergedHeaders.sorted(by: { $0.key < $1.key }) {
            response.append(Data("\(key): \(value)\r\n".utf8))
        }
        response.append(Data("\r\n".utf8))
        response.append(body)

        response.withUnsafeBytes { buffer in
            guard let baseAddress = buffer.baseAddress else { return }
            var bytesSent = 0
            while bytesSent < buffer.count {
                let written = Darwin.send(client, baseAddress.advanced(by: bytesSent), buffer.count - bytesSent, 0)
                if written <= 0 {
                    break
                }
                bytesSent += written
            }
        }
    }
}

private enum SocketError: LocalizedError {
    case setupFailed(String)

    var errorDescription: String? {
        switch self {
        case .setupFailed(let message):
            return message
        }
    }
}

private struct HTTPRequest {
    let method: String
    let path: String
    let queryItems: [String: String]
    let body: Data

    init?(data: Data) {
        guard let headerEnd = data.headerEndIndex(),
              let text = String(data: data.subdata(in: 0..<headerEnd), encoding: .utf8),
              let headerBoundary = text.range(of: "\r\n\r\n") else {
            return nil
        }

        let headerText = String(text[..<headerBoundary.lowerBound])
        let lines = headerText.split(separator: "\r\n")
        guard let requestLine = lines.first else {
            return nil
        }

        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            return nil
        }

        method = String(parts[0])
        let rawPath = String(parts[1])
        if let components = URLComponents(string: rawPath) {
            path = components.path
            queryItems = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        } else {
            path = rawPath
            queryItems = [:]
        }

        body = data.subdata(in: headerEnd..<data.count)
    }
}

private extension Data {
    func headerEndIndex() -> Int? {
        let marker = Data("\r\n\r\n".utf8)
        guard let range = range(of: marker) else { return nil }
        return range.upperBound
    }

    func contentLength(upTo headerEnd: Int) -> Int? {
        guard headerEnd <= count,
              let headerText = String(data: subdata(in: 0..<headerEnd), encoding: .utf8) else {
            return nil
        }

        for line in headerText.split(separator: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0].lowercased() == "content-length" else {
                continue
            }
            return Int(parts[1].trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return nil
    }
}

private struct InputPayload: Decodable {
    let x: Double
    let y: Double
}

private struct PointerInputPayload: Decodable {
    let phase: InputEventInjector.PointerPhase
    let x: Double
    let y: Double
}

private struct ScrollInputPayload: Decodable {
    let deltaX: Double
    let deltaY: Double
    let x: Double
    let y: Double
}

private struct GestureInputPayload: Decodable {
    let action: InputEventInjector.GestureAction
    let x: Double
    let y: Double
}

private struct SessionEnvelope<Payload: Codable>: Codable {
    let session: String
    let payload: Payload
}

private struct CandidateEnvelope: Codable {
    let session: String
    let role: SignalRole
    let payload: ICECandidate
}

private struct ConnectPayload: Decodable {
    let session: String?
    let metrics: ViewerMetrics?
}

private struct CandidatesResponse: Codable {
    let candidates: [ICECandidate]
}

private struct ConfigurationResponse: Codable {
    let sessionToken: String
    let frameRate: Int
    let maxBitrateKbps: Int
}
