import SwiftUI

@main
struct CaptionFloatApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.settings)
                .environmentObject(model.translator)
                .environmentObject(model.pip)
                .onAppear {
                    model.start()
                }
        }
    }
}
