import Foundation

/// Turns a downloaded 3D model (a .zip from a model library, a Blender file, FBX or OBJ) into
/// a binary glTF with its textures packed in, by running Blender in the background. glTF and
/// GLB files pass straight through. Not available inside the sandboxed app.
public enum BlenderConverter {
    public enum ConvertError: Error, CustomStringConvertible {
        case noBlender, noModelInArchive, failed(String)
        public var description: String {
            switch self {
            case .noBlender: "Fant ikke Blender (/Applications/Blender.app)"
            case .noModelInArchive: "Fant ingen 3D-modell (.blend, .fbx, .obj, .glb) i arkivet"
            case .failed(let s): "Blender-konvertering feilet: \(s)"
            }
        }
    }

    public static var blenderPath: String {
        ProcessInfo.processInfo.environment["BLENDER"] ?? "/Applications/Blender.app/Contents/MacOS/Blender"
    }

    /// The model file to use inside an extracted archive: glTF first, then FBX, OBJ and last a
    /// Blender file (library .blend files can carry stray object scales; FBX and OBJ hold
    /// the model's real size).
    static func pick(in dir: URL) -> URL? {
        let fm = FileManager.default
        var all: [URL] = []
        if let en = fm.enumerator(at: dir, includingPropertiesForKeys: nil) {
            for case let u as URL in en where !u.path.contains("__MACOSX") { all.append(u) }
        }
        for ext in ["glb", "gltf", "fbx", "obj", "blend"] {
            if let u = all.filter({ $0.pathExtension.lowercased() == ext }).sorted(by: { $0.path.count < $1.path.count }).first { return u }
        }
        return nil
    }

    /// Returns a .glb (or .gltf) file for `input`, converting when needed into `workDir`.
    public static func glb(for input: URL, workDir: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        var src = input
        if input.pathExtension.lowercased() == "zip" {
            let out = workDir.appendingPathComponent("unzipped")
            try? fm.removeItem(at: out)
            try run("/usr/bin/ditto", ["-x", "-k", input.path, out.path])
            guard let m = pick(in: out) else { throw ConvertError.noModelInArchive }
            src = m
        }
        let ext = src.pathExtension.lowercased()
        if ext == "glb" || ext == "gltf" { return src }
        guard fm.isExecutableFile(atPath: blenderPath) else { throw ConvertError.noBlender }
        let script = workDir.appendingPathComponent("to_glb.py")
        try pythonScript.write(to: script, atomically: true, encoding: .utf8)
        let dst = workDir.appendingPathComponent(src.deletingPathExtension().lastPathComponent + ".glb")
        try? fm.removeItem(at: dst)
        // Downloaded files are untrusted: never run Python embedded in a .blend.
        try run(blenderPath, ["--background", "--factory-startup", "--disable-autoexec", "--python", script.path, "--", src.path, dst.path])
        guard fm.fileExists(atPath: dst.path) else { throw ConvertError.failed("ingen .glb skrevet") }
        return dst
    }

    static func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let text = String(data: out, encoding: .utf8) ?? ""
            throw ConvertError.failed(String(text.suffix(600)))
        }
    }

    /// Opens or imports the model in an empty scene and exports every mesh as GLB, modifiers
    /// applied, textures packed in.
    static let pythonScript = """
    import bpy, sys
    argv = sys.argv[sys.argv.index("--") + 1:]
    src, dst = argv[0], argv[1]
    ext = src.lower().rsplit(".", 1)[-1]
    if ext == "blend":
        bpy.ops.wm.open_mainfile(filepath=src)
    else:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        if ext == "fbx":
            bpy.ops.import_scene.fbx(filepath=src)
        elif ext == "obj":
            bpy.ops.wm.obj_import(filepath=src)
        else:
            raise SystemExit("unsupported: " + ext)
    # A scene modelled in other units (scale_length 0.01: centimetres) is scaled to metres; the
    # glTF exporter ignores the unit scale.
    sl = bpy.context.scene.unit_settings.scale_length
    if abs(sl - 1.0) > 1e-6:
        for ob in bpy.context.scene.objects:
            if ob.parent is None:
                ob.scale = [v * sl for v in ob.scale]
                ob.location = [v * sl for v in ob.location]
        print("unit scale", sl)
    # Keep only renderable geometry: no cameras, lights or helper empties in the export.
    for ob in list(bpy.data.objects):
        if ob.type not in {"MESH", "EMPTY"}:
            bpy.data.objects.remove(ob, do_unlink=True)
    # Textures referenced from disk are packed so the GLB carries them.
    try:
        bpy.ops.file.pack_all()
    except Exception as e:
        print("pack_all:", e)
    bpy.ops.export_scene.gltf(filepath=dst, export_format="GLB", export_apply=True, export_yup=True,
                              export_texcoords=True, export_normals=True, export_materials="EXPORT", export_cameras=False, export_lights=False)
    print("WROTE", dst)
    """
}
