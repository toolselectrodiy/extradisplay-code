import ApplicationServices
import Foundation
@preconcurrency import LiveKitWebRTC

final class NativeWebRTCStreamer: NSObject, @unchecked Sendable {
    enum StreamError: LocalizedError {
        case noDesktopSource
        case peerConnectionFailed
        case videoTrackFailed

        var errorDescription: String? {
            switch self {
            case .noDesktopSource:
                return "Could not find the ExtraDisplay virtual display as a capturable desktop source."
            case .peerConnectionFailed:
                return "Could not create the native WebRTC peer connection."
            case .videoTrackFailed:
                return "Could not attach the virtual display capture track to WebRTC."
            }
        }
    }

    private let queue = DispatchQueue(label: "extradisplay.native-webrtc")
    private let factory = LKRTCPeerConnectionFactory(
        encoderFactory: LKRTCDefaultVideoEncoderFactory(),
        decoderFactory: LKRTCDefaultVideoDecoderFactory()
    )

    private weak var signaling: StreamingServer?
    private var configuration: StreamingConfiguration?
    private var statusHandler: (@Sendable (String) -> Void)?
    private var sourceList: LKRTCDesktopMediaList?
    private var videoSource: LKRTCVideoSource?
    private var videoTrack: LKRTCVideoTrack?
    private var capturer: LKRTCDesktopCapturer?
    private var screenCaptureKitCapturer: ScreenCaptureKitDisplayCapturer?
    private var peerConnection: LKRTCPeerConnection?
    private var pollTimer: DispatchSourceTimer?
    private var handledOfferSDP: String?
    private var handledRemoteCandidateKeys: Set<String> = []
    private var remoteDescriptionApplied = false

    func start(
        configuration: StreamingConfiguration,
        signaling: StreamingServer,
        statusHandler: @escaping @Sendable (String) -> Void
    ) throws {
        stop()
        self.configuration = configuration
        self.signaling = signaling
        self.statusHandler = statusHandler

        let videoSource = factory.videoSource(forScreenCast: true)
        videoSource.adaptOutputFormat(toWidth: 3840, height: 2160, fps: Int32(configuration.frameRate))
        self.videoSource = videoSource

        let captureSize = displayCaptureSize(for: configuration.displayID)
        let captureWidth = captureSize.width
        let captureHeight = captureSize.height
        videoSource.adaptOutputFormat(toWidth: Int32(captureWidth), height: Int32(captureHeight), fps: Int32(configuration.frameRate))

        let screenCaptureKitCapturer = ScreenCaptureKitDisplayCapturer()
        self.screenCaptureKitCapturer = screenCaptureKitCapturer
        screenCaptureKitCapturer.start(
            displayID: configuration.displayID,
            width: captureWidth,
            height: captureHeight,
            fps: configuration.frameRate,
            videoSource: videoSource,
            statusHandler: statusHandler
        )
        statusHandler("Preparing the extended display stream.")
        startPolling()
    }

    private func displayCaptureSize(for displayID: CGDirectDisplayID) -> (width: Int, height: Int) {
        var width = max(640, Int(CGDisplayPixelsWide(displayID)))
        var height = max(480, Int(CGDisplayPixelsHigh(displayID)))

        if let mode = CGDisplayCopyDisplayMode(displayID) {
            width = max(width, mode.pixelWidth)
            height = max(height, mode.pixelHeight)
        }

        return (width, height)
    }

    func stop() {
        pollTimer?.cancel()
        pollTimer = nil
        handledOfferSDP = nil
        handledRemoteCandidateKeys.removeAll()
        remoteDescriptionApplied = false

        peerConnection?.close()
        peerConnection = nil
        videoTrack = nil

        capturer?.stopCapture()
        capturer = nil
        screenCaptureKitCapturer?.stop()
        screenCaptureKitCapturer = nil
        videoSource = nil
        sourceList = nil
        configuration = nil
        signaling = nil
    }

    private func startPolling() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(300))
        timer.setEventHandler { [weak self] in
            self?.pollSignaling()
        }
        pollTimer = timer
        timer.resume()
    }

    private func pollSignaling() {
        guard let signaling else { return }

        if let offer = signaling.currentViewerOffer(), offer.sdp != handledOfferSDP {
            handledOfferSDP = offer.sdp
            createAnswer(for: offer)
        }

        guard let peerConnection, remoteDescriptionApplied else { return }
        for candidate in signaling.takeViewerCandidates() {
            guard !handledRemoteCandidateKeys.contains(candidate.key) else { continue }
            handledRemoteCandidateKeys.insert(candidate.key)
            let rtcCandidate = LKRTCIceCandidate(
                sdp: candidate.candidate,
                sdpMLineIndex: candidate.sdpMLineIndex ?? 0,
                sdpMid: candidate.sdpMid
            )
            peerConnection.add(rtcCandidate) { [weak self] error in
                if error != nil {
                    self?.statusHandler?("The browser connection had trouble. Try Reconnect if the video does not start.")
                }
            }
        }
    }

    private func createAnswer(for offer: SessionDescription) {
        guard let configuration, let videoSource else { return }
        handledRemoteCandidateKeys.removeAll()
        remoteDescriptionApplied = false

        let rtcConfiguration = LKRTCConfiguration()
        rtcConfiguration.sdpSemantics = .unifiedPlan
        rtcConfiguration.continualGatheringPolicy = .gatherContinually
        rtcConfiguration.iceServers = []
        rtcConfiguration.tcpCandidatePolicy = .enabled

        let constraints = LKRTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let peerConnection = factory.peerConnection(
            with: rtcConfiguration,
            constraints: constraints,
            delegate: self
        ) else {
            statusHandler?("Could not start the browser connection.")
            return
        }

        let videoTrack = factory.videoTrack(with: videoSource, trackId: "extradisplay-video")
        guard let sender = peerConnection.add(videoTrack, streamIds: ["extradisplay"]) else {
            statusHandler?("Could not prepare the video stream.")
            return
        }

        let parameters = sender.parameters
        if parameters.encodings.isEmpty {
            parameters.encodings = [LKRTCRtpEncodingParameters()]
        }
        parameters.encodings[0].maxBitrateBps = NSNumber(value: configuration.maxBitrateKbps * 1000)
        parameters.encodings[0].maxFramerate = NSNumber(value: configuration.frameRate)
        sender.parameters = parameters

        self.peerConnection = peerConnection
        self.videoTrack = videoTrack

        let remoteDescription = LKRTCSessionDescription(type: .offer, sdp: offer.sdp)
        peerConnection.setRemoteDescription(remoteDescription) { [weak self] error in
            guard let self else { return }
            if error != nil {
                self.statusHandler?("The browser connection was rejected. Try Reconnect.")
                return
            }
            self.remoteDescriptionApplied = true

            peerConnection.answer(for: constraints) { [weak self] answer, error in
                guard let self else { return }
                if error != nil {
                    self.statusHandler?("Could not answer the browser connection.")
                    return
                }
                guard let answer else {
                    self.statusHandler?("Could not answer the browser connection.")
                    return
                }

                peerConnection.setLocalDescription(answer) { [weak self] error in
                    guard let self else { return }
                    if error != nil {
                        self.statusHandler?("Could not finish the browser connection.")
                        return
                    }
                    self.signaling?.publishSenderAnswer(SessionDescription(sdp: answer.sdp, type: "answer"))
                    self.statusHandler?("Connecting to the browser.")
                }
            }
        }
    }

    private func findDesktopSource(for displayID: CGDirectDisplayID) throws -> LKRTCDesktopSource {
        let sourceList = LKRTCDesktopMediaList(type: .screen, delegate: self)
        self.sourceList = sourceList
        _ = sourceList.updateSourceList(true, updateAllThumbnails: false)

        let sources = sourceList.getSources()
        if let exactSource = sources.first(where: { source in
            source.name.localizedCaseInsensitiveContains("ExtraDisplay")
                || source.sourceId == "\(displayID)"
                || source.sourceId.localizedCaseInsensitiveContains("\(displayID)")
        }) {
            return exactSource
        }

        if let fallbackSource = sources.last {
            statusHandler?("Preparing the selected display.")
            return fallbackSource
        }

        throw StreamError.noDesktopSource
    }
}

extension NativeWebRTCStreamer: LKRTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange stateChanged: LKRTCSignalingState) {}

    func peerConnection(_ peerConnection: LKRTCPeerConnection, didAdd stream: LKRTCMediaStream) {}

    func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove stream: LKRTCMediaStream) {}

    func peerConnectionShouldNegotiate(_ peerConnection: LKRTCPeerConnection) {}

    func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceConnectionState) {
        statusHandler?(newState.friendlyMessage)
    }

    func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceGatheringState) {
        statusHandler?(newState.friendlyMessage)
    }

    func peerConnection(_ peerConnection: LKRTCPeerConnection, didGenerate candidate: LKRTCIceCandidate) {
        signaling?.publishSenderCandidate(
            ICECandidate(
                candidate: candidate.sdp,
                sdpMid: candidate.sdpMid,
                sdpMLineIndex: candidate.sdpMLineIndex
            )
        )
    }

    func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove candidates: [LKRTCIceCandidate]) {}

    func peerConnection(_ peerConnection: LKRTCPeerConnection, didOpen dataChannel: LKRTCDataChannel) {}

    func peerConnection(
        _ peerConnection: LKRTCPeerConnection,
        didFailToGatherIceCandidate event: LKRTCIceCandidateErrorEvent
    ) {
        statusHandler?("The browser connection had trouble. Try Reconnect if the video does not start.")
    }
}

extension NativeWebRTCStreamer: LKRTCDesktopCapturerDelegate {
    func didSourceCaptureStart(_ capturer: LKRTCDesktopCapturer) {
        statusHandler?("Display capture is running.")
    }

    func didSourceCapturePaused(_ capturer: LKRTCDesktopCapturer) {
        statusHandler?("Display capture paused.")
    }

    func didSourceCaptureStop(_ capturer: LKRTCDesktopCapturer) {
        statusHandler?("Display capture stopped.")
    }

    func didSourceCaptureError(_ capturer: LKRTCDesktopCapturer) {
        statusHandler?("Display capture failed. Check Screen Recording permission for ExtraDisplay.")
    }
}

extension NativeWebRTCStreamer: LKRTCDesktopMediaListDelegate {
    func didDesktopSourceAdded(_ source: LKRTCDesktopSource) {}

    func didDesktopSourceRemoved(_ source: LKRTCDesktopSource) {}

    func didDesktopSourceNameChanged(_ source: LKRTCDesktopSource) {}

    func didDesktopSourceThumbnailChanged(_ source: LKRTCDesktopSource) {}
}

private extension LKRTCIceConnectionState {
    var friendlyMessage: String {
        switch self {
        case .new:
            return "Preparing browser connection."
        case .checking:
            return "Connecting to the browser."
        case .connected:
            return "Browser connected."
        case .completed:
            return "Browser connected."
        case .failed:
            return "Browser connection failed. Try Reconnect."
        case .disconnected:
            return "Browser disconnected. Try Reconnect."
        case .closed:
            return "Browser connection closed."
        case .count:
            return "Checking browser connection."
        @unknown default:
            return "Checking browser connection."
        }
    }
}

private extension LKRTCIceGatheringState {
    var friendlyMessage: String {
        switch self {
        case .new:
            return "Preparing browser connection."
        case .gathering:
            return "Discovering the browser connection."
        case .complete:
            return "Browser connection ready."
        @unknown default:
            return "Checking browser connection."
        }
    }
}
