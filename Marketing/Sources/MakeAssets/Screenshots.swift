import SwiftUI

/// Turns raw Simulator captures into captioned App Store screenshots.
///
/// Raw files live in `<rawDir>/<device>/<NN>-<scene>.png` where device is `iphone-6.9`,
/// `iphone-6.3` or `ipad-13` (App Store Connect screenshot slots).
/// Output keeps the capture's exact pixel size (iPhone 17 Pro Max 1320×2868, iPad Pro 13" 2064×2752).
enum Screenshots {
    struct Caption {
        let title: String
        let subtitle: String
    }

    /// Ordered to tell the story: the goal, how you play together, the board, the twist, the modes.
    static let captions: [String: Caption] = [
        "win": Caption(title: "Line up exactly five", subtitle: "First to five in a row wins"),
        "versus": Caption(title: "Play a friend nearby", subtitle: "Over WiFi or Bluetooth"),
        "midgame": Caption(title: "A board with no edges", subtitle: "It grows as you play"),
        "overline": Caption(title: "Six? Doesn't count.", subtitle: "Only exactly five wins"),
        "menu": Caption(title: "Play your way", subtitle: "Same device, nearby or online"),
    ]

    @MainActor
    static func renderAll(raw: URL, to out: URL) throws {
        let fm = FileManager.default
        for device in ["iphone-6.9", "iphone-6.3", "ipad-13"] {
            let dir = raw.appending(path: device)
            guard let files = try? fm.contentsOfDirectory(atPath: dir.path).filter({ $0.hasSuffix(".png") }).sorted(),
                  !files.isEmpty else { continue }
            let outDir = out.appending(path: device)
            try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
            for file in files {
                let stem = String(file.dropLast(4))
                let scene = stem.split(separator: "-", maxSplits: 1).last.map(String.init) ?? stem
                guard let caption = captions[scene] else { print("skip \(file): no caption"); continue }
                let image = try Output.load(dir.appending(path: file))
                let size = CGSize(width: image.width, height: image.height)
                let view = FramedShot(image: image, caption: caption, isPad: device.hasPrefix("ipad"), size: size)
                try Output.png(view, size: size, to: outDir.appending(path: "\(stem).png"))
            }
        }
    }
}

struct FramedShot: View {
    let image: CGImage
    let caption: Screenshots.Caption
    let isPad: Bool
    let size: CGSize

    var body: some View {
        let w = size.width
        let deviceScale: CGFloat = isPad ? 0.78 : 0.76
        let screenW = w * deviceScale
        let screenH = screenW * CGFloat(image.height) / CGFloat(image.width)
        let bezel = w * (isPad ? 0.016 : 0.024)
        let screenRadius = screenW * (isPad ? 0.035 : 0.14)

        ZStack(alignment: .top) {
            Brand.nightGradient
            NightBackdrop(size: size, safe: CGRect(x: w * 0.1, y: size.height * 0.02, width: w * 0.8, height: size.height * 0.96),
                          cell: w / (isPad ? 12 : 8))
                .opacity(0.9)
            VStack(spacing: size.height * (isPad ? 0.034 : 0.036)) {
                VStack(spacing: w * 0.018) {
                    Text(caption.title)
                        .font(Brand.title(w * (isPad ? 0.062 : 0.085)))
                        .foregroundStyle(Brand.caption)
                    Text(caption.subtitle)
                        .font(Brand.body(w * (isPad ? 0.032 : 0.045)))
                        .foregroundStyle(Brand.subcaption)
                }
                .multilineTextAlignment(.center)
                .padding(.top, size.height * (isPad ? 0.055 : 0.07))

                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: screenW, height: screenH)
                    .clipShape(RoundedRectangle(cornerRadius: screenRadius, style: .continuous))
                    .padding(bezel)
                    .background(
                        RoundedRectangle(cornerRadius: screenRadius + bezel, style: .continuous)
                            .fill(Color(white: 0.06))
                            .overlay(
                                RoundedRectangle(cornerRadius: screenRadius + bezel, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.16), lineWidth: bezel * 0.12)
                            )
                    )
                    .shadow(color: .black.opacity(0.5), radius: w * 0.03, y: w * 0.012)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
    }
}
