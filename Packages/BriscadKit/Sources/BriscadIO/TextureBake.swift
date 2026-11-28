import BriscadCore
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Procedural material tiles as PNG images (for exports).
enum TextureBake {
    static func png(_ m: Material, size n: Int = 512) -> Data? {
        var px = TextureSynth.rgba(m, size: n)
        let data = NSMutableData()
        let ok: Bool = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let img = ctx.makeImage(),
                  let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return false }
            CGImageDestinationAddImage(dest, img, nil)
            return CGImageDestinationFinalize(dest)
        }
        return ok ? data as Data : nil
    }
}
