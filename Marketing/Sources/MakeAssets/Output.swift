import SwiftUI
import ImageIO
import UniformTypeIdentifiers

enum Output {
    /// Renders `view` at exactly `size` pixels and writes an opaque PNG (App Store Connect rejects alpha).
    @MainActor
    static func png<V: View>(_ view: V, size: CGSize, to url: URL) throws {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.cgImage else { throw Failure("Could not render \(url.lastPathComponent)") }
        try writeOpaque(image, size: size, to: url)
    }

    static func writeOpaque(_ image: CGImage, size: CGSize, to url: URL) throws {
        let w = Int(size.width), h = Int(size.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw Failure("No bitmap context")
        }
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let opaque = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure("Could not create \(url.path)")
        }
        CGImageDestinationAddImage(dest, opaque, nil)
        guard CGImageDestinationFinalize(dest) else { throw Failure("Could not write \(url.path)") }
        print("wrote \(url.path)  \(w)x\(h)")
    }

    static func load(_ url: URL) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw Failure("Can't read \(url.path)") }
        return img
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}
