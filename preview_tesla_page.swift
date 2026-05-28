import Foundation

@main
struct TeslaPagePreview {
    static func main() throws {
        let configuration = StreamingConfiguration(
            displayID: 1,
            frameRate: 30,
            maxBitrateKbps: 20_000,
            enableInputForwarding: true,
            sessionToken: "preview"
        )

        let outputURL = URL(fileURLWithPath: "/tmp/extradisplay-tesla-preview.html")
        try TeslaPage.viewerHTML(configuration: configuration)
            .write(to: outputURL, atomically: true, encoding: .utf8)

        print(outputURL.path)
    }
}
