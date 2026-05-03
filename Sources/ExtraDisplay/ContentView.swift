import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var controller: ExtraDisplayController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            inputForwardingControl
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [Color(red: 0.98, green: 0.96, blue: 0.92), Color(red: 0.92, green: 0.95, blue: 0.98)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var header: some View {
        VStack(alignment: .center, spacing: 14) {

            VStack(alignment: .leading, spacing: 8) {
                Text("Stream extended display to web browser over Wi-Fi.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)

            VStack(alignment: .center, spacing: 12) {
                startStopButton
                statusBar

                if controller.isRunning {
                    Divider()
                        .padding(.top, 2)
                    addressPanel
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            Divider()
                .padding(.top, 2)
        }
    }

    private var startStopButton: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(controller.isRunning ? Color(red: 0.78, green: 0.18, blue: 0.18) : Color(red: 0.03, green: 0.42, blue: 0.92))
            RoundedRectangle(cornerRadius: 14)
                .stroke(.white.opacity(0.35), lineWidth: 1)
            HStack(spacing: 8) {
                Image(systemName: controller.isRunning ? "stop.fill" : "play.fill")
                    .font(.system(size: 16, weight: .bold))
                Text(controller.isRunning ? "Stop" : "Start")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white)
        }
        .frame(width: 190, height: 48)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 5)
        .onTapGesture {
            controller.toggleStreaming()
        }
        .accessibilityElement()
        .accessibilityLabel(controller.isRunning ? "Stop" : "Start")
        .accessibilityAddTraits(.isButton)
    }

    private var inputForwardingControl: some View {
        HStack(spacing: 18) {
            Toggle(
                "Use default port",
                isOn: Binding(
                    get: { controller.useDefaultPort },
                    set: { controller.setUseDefaultPort($0) }
                )
            )
                .disabled(controller.isRunning)

            TextField("Port", text: $controller.customPortText)
                .frame(width: 72)
                .textFieldStyle(.roundedBorder)
                .disabled(controller.useDefaultPort || controller.isRunning)

            Divider()
                .frame(height: 22)

            Toggle(
                "Enable touch",
                isOn: Binding(
                    get: { controller.enableTouchInput },
                    set: { controller.setTouchInputEnabled($0) }
                )
            )
        }
        .font(.system(size: 13, weight: .medium, design: .rounded))
    }

    private var addressPanel: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Visit this address in the web browser from another computer:")
                    .font(.system(size: 13, weight: .medium, design: .rounded))

                AddressBarView(address: controller.browserURLString)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)

            Text(statusMessage)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(statusTextColor)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 2)
    }

    private var statusMessage: String {
        if let lastError = controller.lastError, !lastError.isEmpty {
            return lastError
        }
        return controller.receiverStatus
    }

    private var statusColor: Color {
        if controller.lastError != nil {
            return Color(red: 0.86, green: 0.16, blue: 0.16)
        }

        let status = controller.receiverStatus.lowercased()
        if status == "server not started yet"
            || status == "server stopped"
            || status == "stopped"
            || status.contains("screen recording access needed")
            || status.contains("try reconnect") {
            return Color(red: 0.86, green: 0.16, blue: 0.16)
        }

        if status.contains("ready")
            || status.contains("streaming")
            || status.contains("live")
            || status.contains("connected") {
            return Color(red: 0.12, green: 0.68, blue: 0.27)
        }

        return Color(red: 1.0, green: 0.58, blue: 0.12)
    }

    private var statusTextColor: Color {
        controller.lastError == nil ? .primary : Color(red: 0.55, green: 0.08, blue: 0.08)
    }

}

private struct AddressBarView: View {
    let address: String

    var body: some View {
        HStack(spacing: 8) {
            SelectAllTextField(text: address)
                .frame(height: 34)

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(address, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color(red: 0.03, green: 0.42, blue: 0.92))
            .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            .help("Copy address")
            .accessibilityLabel("Copy address")
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct SelectAllTextField: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> SelectAllNSTextField {
        let textField = SelectAllNSTextField()
        textField.isEditable = false
        textField.isSelectable = true
        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.lineBreakMode = .byTruncatingTail
        textField.cell?.usesSingleLineMode = true
        textField.font = NSFont.monospacedSystemFont(ofSize: 22, weight: .bold)
        textField.textColor = NSColor.labelColor
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return textField
    }

    func updateNSView(_ nsView: SelectAllNSTextField, context: Context) {
        nsView.stringValue = text
    }
}

private final class SelectAllNSTextField: NSTextField {
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        currentEditor()?.selectAll(nil)
    }
}
