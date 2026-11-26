import AVFoundation
import CoreImage

/// Converts a Simulator screen recording into an App Store app preview:
/// exact accepted resolution, constant 30 fps, H.264 High@4.0 at ~11 Mbps, and a silent
/// stereo AAC 256 kbps / 44.1 kHz track (App Store Connect expects an enabled audio track).
enum Preview {
    static let fps: Int32 = 30

    static func convert(input: URL, output: URL, size: CGSize, start: Double, duration: Double) async throws {
        let asset = AVURLAsset(url: input)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure("no video track") }
        let total = try await asset.load(.duration).seconds
        guard start < total else { throw Failure(String(format: "recording is only %.1fs", total)) }
        if start + duration > total {
            // Simulator recordings stop emitting frames while the screen is still, so the file can be
            // shorter than the recording; the last frame is held to fill the remaining time.
            print(String(format: "note: holding the last frame for %.1fs", start + duration - total))
        }

        let reader = try AVAssetReader(asset: asset)
        let readerOutput = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        reader.add(readerOutput)
        guard reader.startReading() else { throw Failure("reader: \(String(describing: reader.error))") }

        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 11_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264High40,
                AVVideoExpectedSourceFrameRateKey: Int(fps),
                AVVideoMaxKeyFrameIntervalKey: Int(fps),
            ] as [String: Any],
        ])
        videoIn.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(videoIn)

        let sampleRate = 44_100.0
        let audioIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256_000,
        ])
        audioIn.expectsMediaDataInRealTime = false
        writer.add(audioIn)

        guard writer.startWriting() else { throw Failure("writer: \(String(describing: writer.error))") }
        writer.startSession(atSourceTime: .zero)

        // Audio: silence, in 1024-frame chunks.
        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2,
            mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        let chunk = 1024
        let totalFrames = Int(duration * sampleRate)
        var written = 0
        /// Appends silence up to `seconds`. Audio and video must be interleaved: AVAssetWriter stops
        /// accepting one track when it runs too far ahead of the other.
        func appendSilence(upTo seconds: Double) async throws {
          let target = min(totalFrames, Int(seconds * sampleRate))
          while written < target {
            let frames = min(chunk, target - written)
            let bytes = frames * 4
            var block: CMBlockBuffer?
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                               customBlockSource: nil, offsetToData: 0, dataLength: bytes,
                                               flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
            CMBlockBufferFillDataBytes(with: 0, blockBuffer: block!, offsetIntoDestination: 0, dataLength: bytes)
            var sample: CMSampleBuffer?
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil, dataBuffer: block!, formatDescription: format!, sampleCount: frames,
                presentationTimeStamp: CMTime(value: CMTimeValue(written), timescale: CMTimeScale(sampleRate)),
                packetDescriptions: nil, sampleBufferOut: &sample)
            while !audioIn.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            audioIn.append(sample!)
            written += frames
          }
        }

        // Video: for each output frame time, show the latest source frame at or before it
        // (Simulator recordings only emit frames when the screen changes).
        let ci = CIContext()
        let frameCount = Int(duration * Double(fps))
        var current: CMSampleBuffer? = nil
        var upcoming: CMSampleBuffer? = readerOutput.copyNextSampleBuffer()
        for n in 0..<frameCount {
            let sourceTime = start + Double(n) / Double(fps)
            while let next = upcoming, next.presentationTimeStamp.seconds <= sourceTime {
                current = next
                upcoming = readerOutput.copyNextSampleBuffer()
            }
            guard let frame = current ?? upcoming, let pixels = frame.imageBuffer else { continue }
            try await appendSilence(upTo: Double(n + 1) / Double(fps) + 0.5)
            while !videoIn.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            guard let pool = adaptor.pixelBufferPool else { throw Failure("no pixel buffer pool") }
            var out: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
            guard let out else { throw Failure("no pixel buffer") }
            ci.render(fill(CIImage(cvPixelBuffer: pixels), into: size), to: out)
            adaptor.append(out, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: fps))
        }
        reader.cancelReading()
        videoIn.markAsFinished()
        try await appendSilence(upTo: duration)

        audioIn.markAsFinished()

        await writer.finishWriting()
        guard writer.status == .completed else { throw Failure("writer: \(String(describing: writer.error))") }
        print("wrote \(output.path)  \(Int(size.width))x\(Int(size.height)) \(duration)s @\(fps)fps")
    }

    /// Prints the preview's properties and saves frames at the given times, for checking.
    static func inspect(_ url: URL, times: [Double], to dir: URL) async throws {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let video = try await asset.loadTracks(withMediaType: .video).first
        let audio = try await asset.loadTracks(withMediaType: .audio)
        if let video {
            let size = try await video.load(.naturalSize)
            let rate = try await video.load(.nominalFrameRate)
            let bitrate = try await video.load(.estimatedDataRate)
            print(String(format: "%@: %.2fs %dx%d %.1f fps %.1f Mbps, audio tracks: %d", url.lastPathComponent,
                         duration, Int(size.width), Int(size.height), rate, bitrate / 1e6, audio.count))
        }
        for track in audio {
            let descs = try await track.load(.formatDescriptions)
            if let asbd = descs.first.flatMap({ CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }) {
                print("  audio: \(asbd.mChannelsPerFrame) ch, \(Int(asbd.mSampleRate)) Hz, format \(asbd.mFormatID == kAudioFormatMPEG4AAC ? "AAC" : String(asbd.mFormatID))")
            }
        }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for t in times {
            let (image, _) = try await gen.image(at: CMTime(seconds: min(t, duration - 0.05), preferredTimescale: 600))
            let out = dir.appending(path: "\(url.deletingPathExtension().lastPathComponent)-\(Int(t))s.png")
            try Output.writeOpaque(image, size: CGSize(width: image.width, height: image.height), to: out)
        }
    }

    /// Scales to cover `size` and centre-crops (source and target ratios differ by well under 1%).
    private static func fill(_ image: CIImage, into size: CGSize) -> CIImage {
        let e = image.extent
        let scale = max(size.width / e.width, size.height / e.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let dx = (scaled.extent.width - size.width) / 2, dy = (scaled.extent.height - size.height) / 2
        return scaled.transformed(by: CGAffineTransform(translationX: -scaled.extent.minX - dx, y: -scaled.extent.minY - dy))
            .cropped(to: CGRect(origin: .zero, size: size))
    }
}
