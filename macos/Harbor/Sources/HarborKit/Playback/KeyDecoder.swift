import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

/// Makes small pictures of a film's key pictures, with the device's own decoder.
public actor KeyDecoder {
    public struct Picture: Sendable {
        public let jpeg: Data
        /// Nothing to be seen: a film goes through black between two scenes.
        public let dark: Bool
    }

    enum Trouble: Error { case setup, decode(OSStatus), picture }

    private let index: FilmIndex, wide: Int
    private let format: CMVideoFormatDescription
    nonisolated(unsafe) private var session: VTDecompressionSession?
    private let context = CIContext(options: [.cacheIntermediates: false])
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    public init(_ index: FilmIndex, wide: Int = 480) throws {
        (self.index, self.wide) = (index, wide)
        format = try Self.format(index)
        session = try Self.open(format)
    }

    deinit { if let session { VTDecompressionSessionInvalidate(session) } }

    private static func open(_ format: CMVideoFormatDescription) throws -> VTDecompressionSession {
        var made: VTDecompressionSession?
        let s = VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &made)
        guard s == noErr, let made else { throw Trouble.decode(s) }
        return made
    }

    private static func format(_ index: FilmIndex) throws -> CMVideoFormatDescription {
        let b = index.setup
        var sets: [[UInt8]] = [], length: Int32 = 4, made: CMVideoFormatDescription?, status: OSStatus = -1
        func take(_ at: inout Int, _ count: Int) throws {
            for _ in 0..<count {
                guard at + 2 <= b.count else { throw Trouble.setup }
                let n = Int(b[at]) << 8 | Int(b[at + 1])
                guard n > 0, at + 2 + n <= b.count else { throw Trouble.setup }
                sets.append(Array(b[at + 2..<at + 2 + n]))
                at += 2 + n
            }
        }
        switch index.codec {
        case .h264:
            guard b.count > 6 else { throw Trouble.setup }
            length = Int32(b[4] & 3) + 1
            var at = 6
            try take(&at, Int(b[5] & 31))
            guard at < b.count else { throw Trouble.setup }
            at += 1
            try take(&at, Int(b[at - 1]))
        case .hevc:
            guard b.count > 22 else { throw Trouble.setup }
            length = Int32(b[21] & 3) + 1
            var at = 23
            for _ in 0..<Int(b[22]) {
                guard at + 3 <= b.count else { throw Trouble.setup }
                let kind = b[at] & 63, count = Int(b[at + 1]) << 8 | Int(b[at + 2]), before = sets.count
                at += 3
                try take(&at, count)
                // Its three kinds of set; notes of the encoder are none.
                if !(32...34).contains(kind) { sets.removeLast(sets.count - before) }
            }
        case .av1:
            let more = [kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms: ["av1C": Data(b)]] as CFDictionary
            status = CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_AV1, width: Int32(index.width), height: Int32(index.height), extensions: more, formatDescriptionOut: &made)
        }
        if index.codec != .av1 {
            guard sets.count >= 2 else { throw Trouble.setup }
            let all = sets.flatMap(\.self), sizes = sets.map(\.count)
            status = all.withUnsafeBufferPointer { all in
                var at = 0
                let places = sizes.map { n in defer { at += n }; return all.baseAddress! + at }
                return index.codec == .h264
                    ? CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: places.count, parameterSetPointers: places, parameterSetSizes: sizes, nalUnitHeaderLength: length, formatDescriptionOut: &made)
                    : CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: places.count, parameterSetPointers: places, parameterSetSizes: sizes, nalUnitHeaderLength: length, extensions: nil, formatDescriptionOut: &made)
            }
        }
        guard status == noErr, let made else { throw Trouble.decode(status) }
        return made
    }

    public func picture(_ data: [UInt8]) throws -> Picture {
        do { return try draw(decode(data)) } catch {
            // The system takes a decoder back at times, when the app was in the background above all.
            if let session { VTDecompressionSessionInvalidate(session) }
            session = try Self.open(format)
            return try draw(decode(data))
        }
    }

    private func decode(_ data: [UInt8]) throws -> CVPixelBuffer {
        guard let session else { throw Trouble.setup }
        var block: CMBlockBuffer?, sample: CMSampleBuffer?, size = data.count
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block,
              CMBlockBufferReplaceDataBytes(with: data, blockBuffer: block, offsetIntoDestination: 0, dataLength: size) == noErr,
              CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample) == noErr, let sample else { throw Trouble.setup }
        nonisolated(unsafe) var got: CVPixelBuffer?, fault: OSStatus = noErr
        let s = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { status, _, image, _, _ in
            fault = status
            if status == noErr { got = image }
        }
        VTDecompressionSessionWaitForAsynchronousFrames(session)
        guard s == noErr, fault == noErr, let got else { throw Trouble.decode(s != noErr ? s : fault) }
        return got
    }

    private func draw(_ buffer: CVPixelBuffer) throws -> Picture {
        // What the film's own data says of its colours goes before the file's word for it. With neither, mpv's rule:
        // a large film has the colours of HD, whatever the system makes of it.
        let large = index.width >= 1280 || index.height > 576
        for (key, said, code, name) in [
            (kCVImageBufferColorPrimariesKey, kCMFormatDescriptionExtension_ColorPrimaries, index.primaries, CVColorPrimariesGetStringForIntegerCodePoint),
            (kCVImageBufferTransferFunctionKey, kCMFormatDescriptionExtension_TransferFunction, index.transfer, CVTransferFunctionGetStringForIntegerCodePoint),
            (kCVImageBufferYCbCrMatrixKey, kCMFormatDescriptionExtension_YCbCrMatrix, index.matrix, CVYCbCrMatrixGetStringForIntegerCodePoint),
        ] as [(CFString, CFString, Int, (Int32) -> Unmanaged<CFString>?)] where CMFormatDescriptionGetExtension(format, extensionKey: said) == nil {
            let code = (1..<256).contains(code) && code != 2 ? code : large ? 1 : 0
            if code > 0, let word = name(Int32(code))?.takeUnretainedValue() { CVBufferSetAttachment(buffer, key, word, .shouldPropagate) }
        }
        let high = Self.high(buffer)
        var image = CIImage(cvPixelBuffer: buffer, options: high ? [.toneMapHDRtoSDR: true] : [:])
        let ratio = CGFloat(index.shownWidth) / CGFloat(index.shownHeight)
        let w = min(CGFloat(wide), (image.extent.height * ratio).rounded()), h = (w / ratio).rounded()
        let scale = CGAffineTransform(scaleX: w / image.extent.width, y: h / image.extent.height)
        image = image.transformed(by: scale, highQualityDownsample: true)
        guard w >= 1, h >= 1, let small = context.createCGImage(image, from: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA8, colorSpace: Self.space) else { throw Trouble.picture }
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { throw Trouble.picture }
        CGImageDestinationAddImage(to, small, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        guard CGImageDestinationFinalize(to) else { throw Trouble.picture }
        return Picture(jpeg: out as Data, dark: Self.dark(small))
    }

    private static func high(_ buffer: CVPixelBuffer) -> Bool {
        guard let word = CVBufferCopyAttachment(buffer, kCVImageBufferTransferFunctionKey, nil) as? String else { return false }
        return word == kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String || word == kCVImageBufferTransferFunction_ITU_R_2100_HLG as String
    }

    /// As good as black all over: even its lightest part.
    static func dark(_ image: CGImage) -> Bool {
        let w = 32, h = 18
        var dots = [UInt8](repeating: 255, count: w * h)
        guard let c = CGContext(data: &dots, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
        c.interpolationQuality = .medium
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return dots.max()! < 20
    }
}
