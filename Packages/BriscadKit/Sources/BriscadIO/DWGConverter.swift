import Foundation

/// DWG import goes through the free ODA File Converter (installed separately): it turns a
/// DWG into DXF, which `DXFImporter` reads. Command line only; the sandboxed app cannot
/// launch other programs.
public enum DWGConverter {
    public static let candidates = [
        "/Applications/ODAFileConverter.app/Contents/MacOS/ODAFileConverter",
        "/Applications/ODA File Converter.app/Contents/MacOS/ODAFileConverter",
    ]

    public static var converterPath: String? { candidates.first { FileManager.default.isExecutableFile(atPath: $0) } }

    public enum Failure: Error, CustomStringConvertible {
        case converterMissing, conversionFailed(String)
        public var description: String {
            switch self {
            case .converterMissing: "ODA File Converter er ikke installert (https://www.opendesign.com/guestfiles/oda_file_converter)."
            case .conversionFailed(let s): "Konverteringen feilet: \(s)"
            }
        }
    }

    /// Converts a DWG to DXF (ACAD2018 ASCII) in a temporary folder and returns the DXF's URL.
    public static func convert(_ dwg: URL) throws -> URL {
        guard let exe = converterPath else { throw Failure.converterMissing }
        let fm = FileManager.default
        let input = fm.temporaryDirectory.appendingPathComponent("briscad-dwg-in-\(UUID().uuidString)")
        let output = fm.temporaryDirectory.appendingPathComponent("briscad-dwg-out-\(UUID().uuidString)")
        try fm.createDirectory(at: input, withIntermediateDirectories: true)
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        try fm.copyItem(at: dwg, to: input.appendingPathComponent(dwg.lastPathComponent))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = [input.path, output.path, "ACAD2018", "DXF", "0", "1", "*.DWG"]
        try p.run()
        p.waitUntilExit()
        let dxf = output.appendingPathComponent(dwg.deletingPathExtension().lastPathComponent + ".dxf")
        guard fm.fileExists(atPath: dxf.path) else { throw Failure.conversionFailed("ingen DXF ble laget (status \(p.terminationStatus))") }
        return dxf
    }
}
