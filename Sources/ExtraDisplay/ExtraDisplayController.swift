import ApplicationServices
import AppKit
import Foundation
import SwiftUI

@MainActor
final class ExtraDisplayController: ObservableObject {
    private static let axPromptKey = "AXTrustedCheckOptionPrompt"
    private static let screenRecordingPermissionMessage = "Please grant Screen Recording permission."
    @Published var availableDisplays: [DisplayDescriptor] = []
    @Published var selectedDisplayID: CGDirectDisplayID = 0
    @Published var frameRate: Int = 30
    @Published var maxBitrateKbps: Int = 20_000
    @Published var enableTouchInput = false
    @Published var virtualDisplayAvailable = NSClassFromString("CGVirtualDisplay") != nil
    @Published var virtualDisplayActive = false
    @Published var isRunning = false
    @Published var lastError: String?
    @Published var accessibilityPermissionGranted = false
    @Published var screenRecordingPermissionGranted = false
    @Published var viewerResolutionLabel = "Waiting for browser"
    @Published var receiverStatus = "Server not started yet"
    @Published var serverPort: UInt16 = 80
    @Published var useDefaultPort = true
    @Published var customPortText = "80"

    private let inputInjector = InputEventInjector()
    private let addressResolver = NetworkAddressResolver()
    private let virtualDisplayManager = VirtualDisplayManager()
    private let nativeStreamer = NativeWebRTCStreamer()
    private var server: StreamingServer?
    private var sessionToken: String
    private var hasPromptedForAccessibilityThisLaunch = false
    private var latestViewerSize = CGSize(width: 3840, height: 2160)
    private var acceptingStreamerStatus = false

    init() {
        sessionToken = Self.makeSessionToken()
        refreshDisplays()
        refreshPermissions()
        if !screenRecordingPermissionGranted {
            DispatchQueue.main.async { [weak self] in
                self?.requestInitialScreenRecordingAccess()
            }
        }
    }

    var statusLine: String {
        if isRunning {
            return browserURLString
        }
        if !virtualDisplayActive && virtualDisplayAvailable {
            return "Server not started"
        }
        return "Ready"
    }

    var browserURLString: String {
        if serverPort == 80 {
            return "http://\(addressResolver.bestAddress())"
        }
        return "http://\(addressResolver.bestAddress()):\(serverPort)"
    }

    var connectionHint: String {
        let host = addressResolver.bestAddress()
        if host == "127.0.0.1" {
            return "Connect your browser device to the Mac's shared Wi-Fi, then refresh after the network comes up."
        }
        if serverPort == 80 {
            return "Your browser device must be on the same shared Wi-Fi network as this Mac. If `car.display` does not resolve, use `http://\(host)`."
        }
        return "Your browser device must be on the same shared Wi-Fi network as this Mac. Port 80 was unavailable, so use `http://\(host):\(serverPort)`."
    }

    func refreshDisplays() {
        availableDisplays = DisplayDescriptor.discover()
        virtualDisplayActive = virtualDisplayManager.isActive && availableDisplays.contains(where: { $0.id == virtualDisplayManager.displayID })
        if selectedDisplayID == 0 || !availableDisplays.contains(where: { $0.id == selectedDisplayID }) {
            selectedDisplayID = availableDisplays.first?.id ?? 0
        }
    }

    func refreshPermissions() {
        let options = [Self.axPromptKey: false] as CFDictionary
        accessibilityPermissionGranted = AXIsProcessTrustedWithOptions(options)
        screenRecordingPermissionGranted = CGPreflightScreenCaptureAccess()
    }

    func openPrivacySettings() {
        openAccessibilitySettings()
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func requestAccessibilityAccess() {
        let options = [Self.axPromptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        hasPromptedForAccessibilityThisLaunch = true
        openAccessibilitySettings()
        refreshPermissions()
    }

    func requestScreenRecordingAccess() {
        _ = CGRequestScreenCaptureAccess()
        openScreenRecordingSettings()
        refreshPermissions()
    }

    func setTouchInputEnabled(_ enabled: Bool) {
        guard enabled else {
            enableTouchInput = false
            return
        }

        refreshPermissions()
        if !accessibilityPermissionGranted {
            requestAccessibilityAccess()
            refreshPermissions()
        }
        enableTouchInput = accessibilityPermissionGranted
    }

    func setUseDefaultPort(_ enabled: Bool) {
        useDefaultPort = enabled
        if enabled {
            customPortText = "80"
            serverPort = 80
        }
    }

    func toggleVirtualDisplay() {
        if virtualDisplayManager.isActive {
            virtualDisplayManager.destroyDisplay()
            virtualDisplayActive = false
            refreshDisplays()
            return
        }

        do {
            let createdID = try virtualDisplayManager.createDefaultDisplay(refreshRate: Double(frameRate))
            virtualDisplayActive = true
            refreshDisplays()
            if availableDisplays.contains(where: { $0.id == createdID }) {
                selectedDisplayID = createdID
                lastError = nil
            } else {
                lastError = "Virtual display was created, but macOS has not exposed it in the active display list yet."
            }
        } catch {
            lastError = error.localizedDescription
            virtualDisplayActive = false
        }
    }

    func toggleStreaming() {
        isRunning ? stopStreaming() : startStreaming()
    }

    func startStreaming() {
        refreshPermissions()
        if !screenRecordingPermissionGranted {
            requestScreenRecordingAccess()
            refreshPermissions()
            if !screenRecordingPermissionGranted {
                isRunning = false
                lastError = Self.screenRecordingPermissionMessage
                receiverStatus = "Screen Recording permission required"
                return
            }
        }

        guard ensureServerRunning() else {
            isRunning = false
            receiverStatus = "Server failed to start"
            return
        }
        refreshDisplays()
        receiverStatus = "Server ready"
        isRunning = true
        lastError = nil
    }

    func handleReceiverConnectRequest(metrics: ViewerMetrics?) -> ReceiverConnectResponse {
        refreshPermissions()
        guard screenRecordingPermissionGranted else {
            lastError = Self.screenRecordingPermissionMessage
            receiverStatus = "Screen Recording permission required"
            return ReceiverConnectResponse(
                status: "error",
                message: Self.screenRecordingPermissionMessage
            )
        }

        guard let server else {
            receiverStatus = "Local server is not running"
            return ReceiverConnectResponse(status: "error", message: "Local server is not running.")
        }

        isRunning = true
        receiverStatus = "Preparing Display 2"
        lastError = nil

        if let metrics {
            updateViewerMetrics(metrics)
        }

        prepareReceiverStream(using: server)

        if let lastError {
            return ReceiverConnectResponse(status: "error", message: lastError)
        }

        return ReceiverConnectResponse(
            status: "streaming",
            message: "Preparing Display 2. Waiting for the Mac WebRTC stream."
        )
    }

    private func prepareReceiverStream(using server: StreamingServer) {
        if virtualDisplayAvailable && !virtualDisplayActive {
            ensureVirtualDisplayReady()
            refreshDisplays()
        }

        guard selectedDisplayID != 0 else {
            lastError = "No display found to stream."
            receiverStatus = "No display found"
            return
        }

        if enableTouchInput && !accessibilityPermissionGranted {
            enableTouchInput = false
            lastError = "Accessibility is still not active for this app, so touch-click forwarding has been turned off for now. Streaming can still start."
        }

        server.refreshSession()
        acceptingStreamerStatus = true
        do {
            try nativeStreamer.start(
                configuration: currentStreamingConfiguration(),
                signaling: server,
                statusHandler: { [weak self] message in
                    Task { @MainActor in
                        guard self?.acceptingStreamerStatus == true else {
                            return
                        }
                        self?.receiverStatus = message
                    }
                }
            )
        } catch {
            acceptingStreamerStatus = false
            lastError = error.localizedDescription
            receiverStatus = "Streaming could not start"
            return
        }

        isRunning = true
        receiverStatus = "Preparing screen sharing"
    }

    func updateViewerMetrics(_ metrics: ViewerMetrics) {
        let normalizedSize = normalizedVirtualDisplaySize(for: metrics)
        let width = Int(normalizedSize.width)
        let height = Int(normalizedSize.height)
        latestViewerSize = CGSize(width: width, height: height)
        viewerResolutionLabel = "\(width)x\(height)"

        guard virtualDisplayAvailable else { return }
        do {
            let createdID = try virtualDisplayManager.createOrResizeDisplay(width: width, height: height, refreshRate: Double(frameRate))
            refreshDisplays()
            if availableDisplays.contains(where: { $0.id == createdID }) {
                selectedDisplayID = createdID
                virtualDisplayActive = true
                lastError = nil
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func normalizedVirtualDisplaySize(for metrics: ViewerMetrics) -> CGSize {
        let minimumWidth = 3840.0
        let minimumHeight = 2160.0
        let maximumWidth = 3840.0
        let maximumHeight = 2160.0

        let rawWidth = max(minimumWidth, Double(metrics.width))
        let rawHeight = max(minimumHeight, Double(metrics.height))

        let width = clamp(ceilToMultiple(rawWidth, multiple: 16), min: minimumWidth, max: maximumWidth)
        let height = clamp(ceilToMultiple(rawHeight, multiple: 16), min: minimumHeight, max: maximumHeight)
        return CGSize(width: width, height: height)
    }

    private func ceilToMultiple(_ value: Double, multiple: Double) -> Double {
        ceil(value / multiple) * multiple
    }

    private func clamp(_ value: Double, min minimum: Double, max maximum: Double) -> Double {
        Swift.max(minimum, Swift.min(maximum, value))
    }

    func stopStreaming() {
        isRunning = false
        acceptingStreamerStatus = false
        nativeStreamer.stop()
        receiverStatus = "Server stopped"
        viewerResolutionLabel = "Waiting for browser"
        lastError = nil
        sessionToken = Self.makeSessionToken()
        if virtualDisplayManager.isActive {
            virtualDisplayManager.destroyDisplay()
            virtualDisplayActive = false
            selectedDisplayID = 0
            refreshDisplays()
        }
        server?.shutdown()
        server = nil
    }

    private func selectedDisplayMetadata() -> FrameMetadata? {
        guard let display = availableDisplays.first(where: { $0.id == selectedDisplayID }) else {
            return nil
        }
        return FrameMetadata(displayID: display.id, displayBounds: display.bounds)
    }

    private func currentStreamingConfiguration() -> StreamingConfiguration {
        StreamingConfiguration(
            displayID: selectedDisplayID,
            frameRate: frameRate,
            maxBitrateKbps: maxBitrateKbps,
            enableInputForwarding: enableTouchInput,
            sessionToken: sessionToken
        )
    }

    private func ensureVirtualDisplayReady() {
        guard virtualDisplayAvailable, !virtualDisplayActive else { return }

        do {
            let createdID = try virtualDisplayManager.createDefaultDisplay(refreshRate: Double(frameRate))
            refreshDisplays()
            if availableDisplays.contains(where: { $0.id == createdID }) {
                selectedDisplayID = createdID
                virtualDisplayActive = true
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func ensureServerRunning() -> Bool {
        guard server == nil else { return true }

        var lastStartError: Error?
        let ports = requestedServerPorts()
        guard !ports.isEmpty else {
            lastError = "Choose a port between 1 and 65535."
            return false
        }

        for port in ports {
            do {
                let server = makeServer(port: port)
                try server.start()
                self.server = server
                serverPort = port
                if useDefaultPort && port != 80 {
                    lastError = "Port 80 was unavailable, so ExtraDisplay is using port \(port)."
                }
                return true
            } catch {
                lastStartError = error
            }
        }

        if let lastStartError {
            lastError = "Could not start local web server: \(lastStartError.localizedDescription)"
        }
        return false
    }

    private func requestInitialScreenRecordingAccess() {
        _ = CGRequestScreenCaptureAccess()
        refreshPermissions()
        if !screenRecordingPermissionGranted {
            receiverStatus = "Screen recording access needed"
        }
    }

    private func requestedServerPorts() -> [UInt16] {
        if useDefaultPort {
            return [80, 8080]
        }

        guard let rawPort = UInt16(customPortText.trimmingCharacters(in: .whitespacesAndNewlines)), rawPort > 0 else {
            return []
        }
        return [rawPort]
    }

    private func makeServer(port: UInt16) -> StreamingServer {
        StreamingServer(
            inputInjector: inputInjector,
            metadataProvider: { [weak self] in
                Self.readFromMain {
                    self?.selectedDisplayMetadata()
                }
            },
            streamingConfigurationProvider: { [weak self] in
                Self.readFromMain {
                    self?.currentStreamingConfiguration()
                }
            },
            inputEnabledProvider: { [weak self] in
                Self.readFromMain {
                    self?.enableTouchInput ?? false
                }
            },
            viewerMetricsHandler: { [weak self] metrics in
                Task { @MainActor in
                    self?.updateViewerMetrics(metrics)
                }
            },
            connectRequestHandler: { [weak self] metrics in
                Self.readFromMain {
                    self?.handleReceiverConnectRequest(metrics: metrics) ?? ReceiverConnectResponse(status: "error", message: "ExtraDisplay is not ready.")
                }
            },
            receiverStatusProvider: { [weak self] in
                let message = Self.readFromMain {
                    self?.receiverStatus ?? "Waiting for browser"
                }
                return ReceiverConnectResponse(status: "status", message: message)
            },
            port: port
        )
    }

    private static func makeSessionToken() -> String {
        String(UUID().uuidString.prefix(8)).lowercased()
    }

    private static func readFromMain<T: Sendable>(_ body: @MainActor @escaping () -> T) -> T {
        if Thread.isMainThread {
            return MainActor.assumeIsolated(body)
        }

        return DispatchQueue.main.sync {
            MainActor.assumeIsolated(body)
        }
    }
}
