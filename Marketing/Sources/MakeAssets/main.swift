import SwiftUI

/// make-assets icon <out.png>
/// make-assets achievements <outDir>            1024×1024 Game Center achievement images
/// make-assets art <outDir>                     header, search results and universal creative assets
/// make-assets screenshots <rawDir> <outDir>    captioned screenshots from raw Simulator captures
/// make-assets preview <in.mov> <out.mp4> <width> <height> <startSeconds> <durationSeconds>
@MainActor
func run() async throws {
    let args = CommandLine.arguments.dropFirst()
    guard let command = args.first else { throw Failure("usage: make-assets icon|art|screenshots …") }
    let rest = Array(args.dropFirst()).map { URL(fileURLWithPath: $0) }
    switch command {
    case "icon":
        guard let out = rest.first else { throw Failure("usage: make-assets icon <out.png>") }
        try Output.png(IconView(), size: CGSize(width: 1024, height: 1024), to: out)
    case "achievements":
        guard let dir = rest.first else { throw Failure("usage: make-assets achievements <outDir>") }
        try AchievementArt.renderAll(to: dir)
    case "art":
        guard let dir = rest.first else { throw Failure("usage: make-assets art <outDir>") }
        try CreativeArt.renderAll(to: dir)
    case "screenshots":
        guard rest.count == 2 else { throw Failure("usage: make-assets screenshots <rawDir> <outDir>") }
        try Screenshots.renderAll(raw: rest[0], to: rest[1])
    case "preview":
        let a = Array(args.dropFirst())
        guard a.count == 6, let w = Double(a[2]), let h = Double(a[3]), let start = Double(a[4]), let dur = Double(a[5]) else {
            throw Failure("usage: make-assets preview <in.mov> <out.mp4> <width> <height> <start> <duration>")
        }
        try await Preview.convert(input: URL(fileURLWithPath: a[0]), output: URL(fileURLWithPath: a[1]),
                                  size: CGSize(width: w, height: h), start: start, duration: dur)
    case "frames":
        // make-assets frames <video> <outDir> [seconds…]
        let a = Array(args.dropFirst())
        guard a.count >= 2 else { throw Failure("usage: make-assets frames <video> <outDir> [seconds…]") }
        let times = a.dropFirst(2).compactMap(Double.init)
        try await Preview.inspect(URL(fileURLWithPath: a[0]), times: times.isEmpty ? [0, 5, 12, 23] : times,
                                  to: URL(fileURLWithPath: a[1]))
    default:
        throw Failure("unknown command \(command)")
    }
}

do {
    try await run()
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
