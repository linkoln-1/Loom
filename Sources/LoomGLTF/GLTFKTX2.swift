import Foundation
import LoomWireBytes

struct GLTFKTX2 {
    private static let signature: [UInt8] = [0xAB, 0x4B, 0x54, 0x58, 0x20, 0x32, 0x30, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A]

    private let width: Int
    private let height: Int
    private let hasAlpha: Bool
    private let level: Range<Int>

    private init?(_ data: Data, maxSourcePixels: Int) {
        func word(_ offset: Int) -> Int { Int(GLTFBytes.u32(data, offset)) }
        func long(_ offset: Int) -> UInt64 {
            LoomWireBytes.word(data, at: data.startIndex + offset, as: UInt64.self)
        }
        guard data.count >= 104, data.starts(with: Self.signature),
              word(12) == 0, word(16) == 1, word(28) == 0, word(32) == 0, word(36) == 1,
              word(44) == 0, long(64) == 0, long(72) == 0 else { return nil }
        let width = word(20), height = word(24), count = word(40)
        guard (4 ... 16_384).contains(width), (4 ... 16_384).contains(height),
              width % 4 == 0, height % 4 == 0, width * height <= maxSourcePixels,
              (1 ... 15).contains(count), max(width, height) >> (count - 1) > 0 else { return nil }

        let dfd = word(48)
        guard dfd == 80 + 24 * count, word(52) == 44, dfd <= data.count - 44,
              word(dfd) == 44, word(dfd + 4) == 0, word(dfd + 8) == 0x0028_0002,
              word(dfd + 16) == 0x0303, long(dfd + 20) == 16 else { return nil }
        let format = word(dfd + 12), sample = word(dfd + 28)
        let transfer = (format >> 16) & 255
        let channel = sample >> 24
        guard format & 255 == 166, format >> 24 == 0, transfer == 1 || transfer == 2,
              sample & 0x00FF_FFFF == 0x007F_0000,
              long(dfd + 32) == 0, GLTFBytes.u32(data, dfd + 40) == .max,
              channel == 0 || channel == 3 || channel == 4 || channel == 6 else { return nil }

        var next = dfd + 44
        let metadata = word(56), length = word(60)
        if length > 0 {
            guard metadata == next, length <= data.count - next, length % 4 == 0,
                  Self.supportsMetadata(data, in: next ..< next + length) else { return nil }
            next += length
        } else if metadata != 0 { return nil }

        for mip in (0 ..< count).reversed() {
            let base = 80 + mip * 24
            let columns = (max(1, width >> mip) + 3) / 4
            let rows = (max(1, height >> mip) + 3) / 4
            let size = columns * rows * 16
            next = (next + 15) & ~15
            guard long(base) == UInt64(next), long(base + 8) == UInt64(size),
                  long(base + 16) == UInt64(size), size <= data.count - next else { return nil }
            next += size
        }
        self.width = width
        self.height = height
        hasAlpha = channel == 3
        level = (next - width * height) ..< next
    }

    private static func supportsMetadata(_ data: Data, in range: Range<Int>) -> Bool {
        var cursor = range.lowerBound
        while cursor < range.upperBound {
            let length = Int(GLTFBytes.u32(data, cursor))
            cursor += 4
            guard length >= 2, length <= range.upperBound - cursor else { return false }
            let start = data.startIndex + cursor
            let entry = data[start ..< start + length]
            guard let separator = entry.firstIndex(of: 0), separator > start else { return false }
            let key = entry[..<separator]
            if key.elementsEqual("KTXorientation".utf8) || key.elementsEqual("KTXswizzle".utf8) {
                let expected = key.elementsEqual("KTXorientation".utf8) ? "rd" : "rgba"
                let value = entry[(separator + 1)...]
                guard value.dropLast(value.last == 0 ? 1 : 0).elementsEqual(expected.utf8) else { return false }
            }
            cursor += (length + 3) & ~3
        }
        return cursor == range.upperBound
    }

    static func rgba(_ data: Data, maxSourcePixels: Int, maxDimension: Int, keepsAlpha: Bool) -> GLTFPNG.Image? {
        guard maxDimension > 0, let texture = Self(data, maxSourcePixels: maxSourcePixels) else { return nil }
        let start = data.startIndex + texture.level.lowerBound
        let bytes = [UInt8](data[start ..< start + texture.level.count])
        return texture.image(bytes, maxDimension: maxDimension, keepsAlpha: keepsAlpha)
    }

    private func image(_ bytes: [UInt8], maxDimension: Int, keepsAlpha: Bool) -> GLTFPNG.Image? {
        var strip = [SIMD64<UInt8>](repeating: .zero, count: width / 4)
        var valid = true
        let image = GLTFPNG.Image.render(width: width, height: height, maxDimension: maxDimension) { row, pixels, offset in
            guard valid else { return }
            if row % 4 == 0 {
                for i in strip.indices {
                    guard let block = GLTFUASTC.decode(bytes, at: row * width + i * 16) else {
                        valid = false
                        return
                    }
                    strip[i] = block
                }
            }
            for i in strip.indices {
                let block = strip[i]
                for x in 0 ..< 4 {
                    let source = (row % 4 * 4 + x) * 4, target = offset + i * 16 + x * 4
                    let alpha = keepsAlpha && hasAlpha ? Int(block[source + 3]) : 255
                    for channel in 0 ..< 3 {
                        pixels[target + channel] = UInt8((Int(block[source + channel]) * alpha + 127) / 255)
                    }
                    pixels[target + 3] = UInt8(alpha)
                }
            }
        }
        return valid ? image : nil
    }
}
