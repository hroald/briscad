import BriscadCore
import Metal

extension TextureSynth {
    /// The material's procedural tile as a mipmapped GPU texture.
    static func makeTexture(_ m: Material, device: MTLDevice) -> MTLTexture? {
        let n = size
        let pixels = rgba(m, size: n)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: true)
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        pixels.withUnsafeBytes { buf in
            tex.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: buf.baseAddress!, bytesPerRow: n * 4)
        }
        return tex
    }
}
