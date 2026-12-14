import AVFoundation
import os

private let log = Logger(subsystem: "com.werhle.RomCast", category: "audio")

/// Decodes Selkies' Opus packets (48 kHz stereo) with Apple's decoder and plays them with a short queue.
final class AudioPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var opusFormat: AVAudioFormat
    private let pcmFormat: AVAudioFormat
    private var converter: AVAudioConverter
    private var framesPerPacket = 960
    private let queue = DispatchQueue(label: "audio.decode")
    private var queuedFrames = 0
    private var decodedPackets = 0
    /// Drop packets when more than this much audio is waiting, to keep delay low.
    private let maxQueuedFrames = 48_000 / 10

    private static func makeDecoder(frames: Int, pcm: AVAudioFormat) -> (AVAudioFormat, AVAudioConverter)? {
        var desc = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatOpus, mFormatFlags: 0,
                                               mBytesPerPacket: 0, mFramesPerPacket: UInt32(frames), mBytesPerFrame: 0,
                                               mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0)
        guard let opus = AVAudioFormat(streamDescription: &desc),
              let conv = AVAudioConverter(from: opus, to: pcm) else { return nil }
        return (opus, conv)
    }

    /// Samples (at 48 kHz) in an Opus packet, read from its TOC byte (RFC 6716 §3.1).
    static func opusFrames(_ packet: Data) -> Int? {
        guard let toc = packet.first else { return nil }
        let config = Int(toc >> 3)
        let perFrame: Int  // in 48 kHz samples
        switch config {
        case 0...11: perFrame = [480, 960, 1920, 2880][config % 4]
        case 12...15: perFrame = [480, 960][config % 2]
        default: perFrame = [120, 240, 480, 960][config % 4]
        }
        let count: Int
        switch toc & 3 {
        case 0: count = 1
        case 1, 2: count = 2
        default:
            guard packet.count > 1 else { return nil }
            count = Int(packet[packet.startIndex + 1] & 0x3F)
        }
        let total = perFrame * count
        return (total > 0 && total <= 5760) ? total : nil
    }

    init?() {
        guard let pcm = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false),
              let (opus, conv) = Self.makeDecoder(frames: 960, pcm: pcm) else { return nil }
        opusFormat = opus
        pcmFormat = pcm
        converter = conv
        #if !os(macOS)
        // Play even with the iPhone's silent switch on, and mix like a game.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: pcm)
        do { try engine.start() } catch { NSLog("audio engine: \(error)"); return nil }
        node.play()
    }

    func stop() {
        node.stop()
        engine.stop()
    }

    func play(_ packet: Data) {
        queue.async { self.decode(packet) }
    }

    private func decode(_ packet: Data) {
        guard !packet.isEmpty, queuedFrames < maxQueuedFrames else { return }
        if let frames = Self.opusFrames(packet), frames != framesPerPacket,
           let (opus, conv) = Self.makeDecoder(frames: frames, pcm: pcmFormat) {
            log.notice("opus packets are \(frames, privacy: .public) samples; decoder rebuilt")
            framesPerPacket = frames
            opusFormat = opus
            converter = conv
        }
        let input = AVAudioCompressedBuffer(format: opusFormat, packetCapacity: 1, maximumPacketSize: packet.count)
        packet.withUnsafeBytes { input.data.copyMemory(from: $0.baseAddress!, byteCount: packet.count) }
        input.byteLength = UInt32(packet.count)
        input.packetCount = 1
        input.packetDescriptions?.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0,
                                                                         mDataByteSize: UInt32(packet.count))
        guard let output = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: 5760) else { return }
        var fed = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            if fed { outStatus.pointee = .noDataNow; return nil }
            fed = true
            outStatus.pointee = .haveData
            return input
        }
        guard status != .error, output.frameLength > 0 else {
            if let error { log.error("opus decode failed: \(error.localizedDescription, privacy: .public)") }
            return
        }
        let frames = Int(output.frameLength)
        decodedPackets += 1
        if decodedPackets == 1 || decodedPackets % 500 == 0 {
            log.notice("audio decoded \(self.decodedPackets, privacy: .public) packets, engine running \(self.engine.isRunning, privacy: .public)")
        }
        queuedFrames += frames
        node.scheduleBuffer(output) { [weak self] in
            self?.queue.async { self?.queuedFrames -= frames }
        }
    }
}
