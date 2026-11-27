import BriscadModel
import SwiftUI

@main
struct BriscadApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: { BriscadDocument() }) { configuration in
            ContentView(document: configuration.document)
        }
        .defaultSize(width: 1280, height: 800)
    }
}
