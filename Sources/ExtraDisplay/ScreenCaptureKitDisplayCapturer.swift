import AVFoundation
import CoreMedia
import Foundation
@preconcurrency import LiveKitWebRTC
import ScreenCaptureKit

final class ScreenCaptureKitDisplayCapturer: NSObject, @unchecked Sendable {
    enum CaptureError: LocalizedError {
        case displayNotFound

        var errorDescription: String? {
            switch self {
            case .displayNotFound:
                return "ExtraDisplay could not find the virtual display."
            }
        }
    }

    private let outputQueue = DispatchQueue(label: "extradisplay.screencapturekit.output")
    private var stream: SCStream?
    private var capturer: LKRTCVideoCapturer?
    private var statusHandler: (@Sendable (String) -> Void)?
    private var hasReportedFirstFrame = false
    private var frameCount = 0

    func start(
        displayID: CGDirectDisplayID,
        width: Int,
        height: Int,
        fps: Int,
        videoSource: LKRTCVideoSource,
        statusHandler: @escaping @Sendable (String) -> Void
    ) {
        stop()
        self.statusHandler = statusHandler
        self.capturer = LKRTCVideoCapturer(delegate: videoSource)

        Task {
            do {
                try await startCapture(displayID: displayID, width: width, height: height, fps: fps)
            } catch {
                statusHandler("Screen sharing could not start: \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        let currentStream = stream
        stream = nil
        capturer = nil
        statusHandler = nil
        hasReportedFirstFrame = false
        frameCount = 0

        if let currentStream {
            Task {
                try? await currentStream.stopCapture()
            }
        }
    }

    private func startCapture(displayID: CGDirectDisplayID, width: Int, height: Int, fps: Int) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.displayNotFound
        }

        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = true
        configuration.capturesAudio = false

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: outputQueue)
        try await stream.startCapture()
        self.stream = stream
        statusHandler?("Sharing has started.")
    }
}

extension ScreenCaptureKitDisplayCapturer: SCStreamOutput {
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .screen, sampleBuffer.isValid, let pixelBuffer = sampleBuffer.imageBuffer, let capturer else {
            return
        }

        if !hasReportedFirstFrame {
            hasReportedFirstFrame = true
            let width = CVPixelBufferGetWidth(pixelBuffer)
            let height = CVPixelBufferGetHeight(pixelBuffer)
            statusHandler?("Video is streaming at \(width)x\(height).")
        }
        frameCount += 1
        if frameCount % 240 == 0 {
            statusHandler?("Streaming is running.")
        }

        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let timestampNs = timestamp.isValid
            ? Int64(CMTimeGetSeconds(timestamp) * 1_000_000_000)
            : DispatchTime.now().uptimeNanoseconds.toInt64Clamped()
        let buffer = LKRTCCVPixelBuffer(pixelBuffer: pixelBuffer)
        let frame = LKRTCVideoFrame(buffer: buffer, rotation: ._0, timeStampNs: timestampNs)
        capturer.delegate?.capturer(capturer, didCapture: frame)
    }
}

private extension UInt64 {
    func toInt64Clamped() -> Int64 {
        Swift.min(self, UInt64(Int64.max)).toInt64()
    }

    func toInt64() -> Int64 {
        Int64(self)
    }
}
