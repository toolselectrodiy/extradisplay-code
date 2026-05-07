import SwiftUI

@main
struct ExtraDisplayApp: App {
    @StateObject private var controller = ExtraDisplayController()

    var body: some Scene {
        WindowGroup("ExtraDisplay 1.0") {
            ContentView()
                .environmentObject(controller)
                .frame(width: 400)
                .fixedSize(horizontal: true, vertical: true)
        }
        .defaultSize(width: 400, height: 245)
        .windowResizability(.contentSize)
    }
}
