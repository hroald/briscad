import AppKit
import BriscadCore
import BriscadIO
import BriscadTools
import SwiftUI

/// Photorealistic still from the camera the viewport shows, rendered by Blender (Cycles) in
/// the background, with a choice of size, quality and sun.
struct PhotoRenderSheet: View {
    let env: ToolEnvironment
    @Environment(\.dismiss) private var dismiss

    enum Size: String, CaseIterable, Identifiable {
        case fullHD = "Full HD (1920 × 1200)", uhd = "4K (3840 × 2400)"
        var id: String { rawValue }
        var pixels: (Int, Int) { self == .uhd ? (3840, 2400) : (1920, 1200) }
    }
    enum Quality: String, CaseIterable, Identifiable {
        case draft = "Utkast (rask)", normal = "Normal", high = "Høy"
        var id: String { rawValue }
        var samples: Int { switch self { case .draft: 32; case .normal: 128; case .high: 256 } }
    }
    enum Sun: String, CaseIterable, Identifiable {
        case morning = "Morgen, sol fra øst", noon = "Midt på dagen, sol fra sør", afternoon = "Ettermiddag, lav sol fra vest", evening = "Kveld, solnedgang"
        var id: String { rawValue }
        var direction: (azimuth: Double, elevation: Double) {
            switch self {
            case .morning: (95, 15)
            case .noon: (180, 38)
            case .afternoon: (255, 18)
            case .evening: (295, 4)
            }
        }
    }

    @State private var size: Size = .fullHD
    @State private var quality: Quality = .normal
    @State private var sun: Sun = .afternoon
    @State private var running = false
    @State private var progress = 0.0
    @State private var status = ""
    @State private var result: URL?
    @State private var image: NSImage?
    @State private var error: String?
    @State private var renderer = PhotoRenderer()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Fotorealistisk bilde").font(.title2.weight(.semibold))
            Text("Fra kameraet du ser gjennom nå. Blender rendrer modellen med sol, himmel og lys fra armaturene; møbler følger laget «Møblering».")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                Picker("Størrelse", selection: $size) { ForEach(Size.allCases) { Text($0.rawValue).tag($0) } }
                Picker("Kvalitet", selection: $quality) { ForEach(Quality.allCases) { Text($0.rawValue).tag($0) } }
                Picker("Lys", selection: $sun) { ForEach(Sun.allCases) { Text($0.rawValue).tag($0) } }
            }
            .disabled(running)
            if !PhotoRenderer.isAvailable {
                Label("Blender er ikke installert (Programmer › Blender). Last ned gratis fra blender.org.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if running || progress > 0 {
                ProgressView(value: progress) { Text(status).font(.callout) }
            }
            if let error { Text(error).foregroundStyle(.red).font(.callout).textSelection(.enabled) }
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 320).clipShape(RoundedRectangle(cornerRadius: 6))
            }
            HStack {
                if let result {
                    Button("Vis i Finder") { NSWorkspace.shared.activateFileViewerSelecting([result]) }
                    Button("Åpne") { NSWorkspace.shared.open(result) }
                }
                Spacer()
                if running {
                    Button("Avbryt") { renderer.cancel() }
                } else {
                    Button("Lukk") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Render") { start() }.keyboardShortcut(.defaultAction).disabled(!PhotoRenderer.isAvailable)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func start() {
        let cam = env.camera
        let (w, h) = size.pixels
        let d = sun.direction
        let request = PhotoRenderer.Request(eye: cam.position, target: cam.target, fovY: cam.fovY, width: w, height: h,
                                            samples: quality.samples, sunAzimuth: d.azimuth, sunElevation: d.elevation)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Briscad-renders")
        let out = folder.appendingPathComponent("Briscad \(stamp.string(from: Date())).png")
        let model = env.model
        running = true; error = nil; image = nil; result = nil; progress = 0; status = "Starter …"
        renderer = PhotoRenderer()
        let r = renderer
        Task {
            do {
                let url = try await r.render(model, request, to: out) { f, s in
                    Task { @MainActor in progress = max(progress, f); status = s }
                }
                result = url
                image = NSImage(contentsOf: url)
            } catch {
                self.error = String(describing: error)
            }
            running = false
        }
    }
}
