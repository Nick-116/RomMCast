import AVFoundation
import CoreMedia

/// Turns Selkies H.264 frames (Annex B) into sample buffers on an AVSampleBufferDisplayLayer,
/// which decodes on the hardware and shows each frame as soon as it arrives.
final class VideoRenderer {
    let layer = AVSampleBufferDisplayLayer()
    var onNeedKeyframe: (() -> Void)?
    var onFirstFrame: (() -> Void)?

    private var format: CMVideoFormatDescription?
    private var sps: Data?
    private var pps: Data?
    private var waitingForKey = true
    private var shownFirst = false
    private var lastKeyRequest = Date.distantPast

    init() {
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
    }

    func render(_ frame: SelkiesConnection.VideoFrame) {
        guard frame.codec == 1 else {
            NSLog("unsupported codec id \(frame.codec); asked for H.264")
            return
        }
        if layer.status == .failed {
            NSLog("display layer failed: \(layer.error?.localizedDescription ?? "?"); flushing")
            layer.flush()
            waitingForKey = true
        }

        var units: [Data] = []
        for nal in Self.splitAnnexB(frame.payload) {
            guard let header = nal.first else { continue }
            switch header & 0x1F {
            case 7: sps = nal
            case 8: pps = nal
            case 9: break // access unit delimiter
            default: units.append(nal)
            }
        }
        if frame.isKey || units.contains(where: { ($0.first ?? 0) & 0x1F == 5 }) {
            rebuildFormatIfNeeded()
            waitingForKey = false
        }
        guard !waitingForKey, let format, !units.isEmpty else {
            requestKeyframe()
            return
        }

        var avcc = Data()
        for nal in units {
            var len = UInt32(nal.count).bigEndian
            avcc.append(Data(bytes: &len, count: 4))
            avcc.append(nal)
        }
        guard let sample = Self.makeSample(avcc, format: format) else { return }
        layer.enqueue(sample)
        if !shownFirst {
            shownFirst = true
            onFirstFrame?()
        }
    }

    private func requestKeyframe() {
        guard Date().timeIntervalSince(lastKeyRequest) > 1 else { return }
        lastKeyRequest = Date()
        onNeedKeyframe?()
    }

    private func rebuildFormatIfNeeded() {
        guard let sps, let pps else { return }
        var newFormat: CMFormatDescription?
        let status = sps.withUnsafeBytes { spsBuf in
            pps.withUnsafeBytes { ppsBuf -> OSStatus in
                let pointers = [spsBuf.bindMemory(to: UInt8.self).baseAddress!,
                                ppsBuf.bindMemory(to: UInt8.self).baseAddress!]
                let sizes = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault, parameterSetCount: 2,
                    parameterSetPointers: pointers, parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4, formatDescriptionOut: &newFormat)
            }
        }
        if status == noErr, let newFormat {
            if let old = format, CMFormatDescriptionEqual(old, otherFormatDescription: newFormat) { return }
            format = newFormat
            let dims = CMVideoFormatDescriptionGetDimensions(newFormat)
            NSLog("video format \(dims.width)x\(dims.height)")
        } else {
            NSLog("could not build H.264 format: \(status)")
        }
    }

    private static func makeSample(_ avcc: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        let count = avcc.count
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
                                                 blockLength: count, blockAllocator: kCFAllocatorDefault,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: count,
                                                 flags: 0, blockBufferOut: &block) == noErr, let block else { return nil }
        let copied = avcc.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block,
                                                                         offsetIntoDestination: 0, dataLength: count) }
        guard copied == noErr else { return nil }
        var sample: CMSampleBuffer?
        var size = count
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
                                        sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil,
                                        sampleSizeEntryCount: 1, sampleSizeArray: &size,
                                        sampleBufferOut: &sample) == noErr, let sample else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }

    /// Splits an Annex B byte stream on 3- and 4-byte start codes.
    static func splitAnnexB(_ data: Data) -> [Data] {
        let bytes = [UInt8](data)
        var starts: [(index: Int, codeLength: Int)] = []
        var i = 0
        while i + 3 <= bytes.count {
            if bytes[i] == 0, bytes[i + 1] == 0 {
                if bytes[i + 2] == 1 { starts.append((i, 3)); i += 3; continue }
                if i + 4 <= bytes.count, bytes[i + 2] == 0, bytes[i + 3] == 1 { starts.append((i, 4)); i += 4; continue }
            }
            i += 1
        }
        var out: [Data] = []
        for (n, s) in starts.enumerated() {
            let begin = s.index + s.codeLength
            let end = n + 1 < starts.count ? starts[n + 1].index : bytes.count
            if end > begin { out.append(Data(bytes[begin..<end])) }
        }
        return out
    }
}
