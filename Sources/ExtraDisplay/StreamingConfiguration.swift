import ApplicationServices
import Foundation

struct StreamingConfiguration: Sendable {
    let displayID: CGDirectDisplayID
    let frameRate: Int
    let maxBitrateKbps: Int
    let enableInputForwarding: Bool
    let sessionToken: String
}

struct FrameMetadata: Sendable {
    let displayID: CGDirectDisplayID
    let displayBounds: CGRect
}

struct ViewerMetrics: Codable, Sendable {
    let width: Int
    let height: Int
    let scale: Double
    let cssWidth: Double?
    let cssHeight: Double?

    init(width: Int, height: Int, scale: Double, cssWidth: Double? = nil, cssHeight: Double? = nil) {
        self.width = width
        self.height = height
        self.scale = scale
        self.cssWidth = cssWidth
        self.cssHeight = cssHeight
    }
}

struct ReceiverConnectResponse: Codable, Sendable {
    let status: String
    let message: String
}
