import SwiftUI

@main
struct ExtraDisplayApp: App {
    @StateObject private var controller = ExtraDisplayController()

    var body: some Scene {
        WindowGroup("ExtraDisplay") {
            ContentView()
                .environmentObject(controller)
                .frame(width: 500)
                .fixedSize(horizontal: true, vertical: true)
        }
        .defaultSize(width: 500, height: 245)
        .windowResizability(.contentSize)
    }
}
