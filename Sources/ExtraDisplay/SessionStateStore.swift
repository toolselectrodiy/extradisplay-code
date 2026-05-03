import Foundation

final class SessionStateStore: @unchecked Sendable {
    private let lock = NSLock()
    private var offer: SessionDescription?
    private var answer: SessionDescription?
    private var viewerSessionToken: String?
    private var viewerCandidates: [ICECandidate] = []
    private var senderCandidates: [ICECandidate] = []
    private var viewerCandidateKeys: Set<String> = []
    private var senderCandidateKeys: Set<String> = []

    let sessionToken: String

    init(sessionToken: String) {
        self.sessionToken = sessionToken
    }

    func reset() {
        lock.lock()
        offer = nil
        answer = nil
        viewerSessionToken = nil
        viewerCandidates.removeAll()
        senderCandidates.removeAll()
        viewerCandidateKeys.removeAll()
        senderCandidateKeys.removeAll()
        lock.unlock()
    }

    func setOffer(_ description: SessionDescription, session: String) {
        lock.lock()
        offer = description
        answer = nil
        viewerSessionToken = session
        viewerCandidates.removeAll()
        senderCandidates.removeAll()
        viewerCandidateKeys.removeAll()
        senderCandidateKeys.removeAll()
        lock.unlock()
    }

    func currentOffer() -> SessionDescription? {
        lock.lock()
        defer { lock.unlock() }
        return offer
    }

    func setAnswer(_ description: SessionDescription) {
        lock.lock()
        answer = description
        lock.unlock()
    }

    func currentAnswer() -> SessionDescription? {
        lock.lock()
        defer { lock.unlock() }
        return answer
    }

    func responseSessionToken() -> String {
        lock.lock()
        defer { lock.unlock() }
        return viewerSessionToken ?? sessionToken
    }

    func appendCandidate(_ candidate: ICECandidate, from role: SignalRole) {
        lock.lock()
        let key = candidate.key
        switch role {
        case .viewer:
            guard !viewerCandidateKeys.contains(key) else {
                lock.unlock()
                return
            }
            viewerCandidateKeys.insert(key)
            viewerCandidates.append(candidate)
        case .sender:
            guard !senderCandidateKeys.contains(key) else {
                lock.unlock()
                return
            }
            senderCandidateKeys.insert(key)
            senderCandidates.append(candidate)
        }
        lock.unlock()
    }

    func takeCandidates(for role: SignalRole) -> [ICECandidate] {
        lock.lock()
        defer { lock.unlock() }

        switch role {
        case .viewer:
            return senderCandidates
        case .sender:
            return viewerCandidates
        }
    }
}

enum SignalRole: String, Codable {
    case viewer
    case sender
}

struct SessionDescription: Codable {
    let sdp: String
    let type: String
}

struct ICECandidate: Codable {
    let candidate: String
    let sdpMid: String?
    let sdpMLineIndex: Int32?

    var key: String {
        "\(sdpMid ?? "")|\(sdpMLineIndex ?? -1)|\(candidate)"
    }
}
