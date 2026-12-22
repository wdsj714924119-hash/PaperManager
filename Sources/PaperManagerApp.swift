import SwiftUI
import SwiftData

@main
struct PaperManagerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: PaperItem.self)
    }
}
