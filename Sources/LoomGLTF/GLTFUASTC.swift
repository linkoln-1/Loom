enum GLTFUASTC {
    private struct Mode {
        let prefix: Int
        let length: Int
        let endpoint: Int
        let weight: Int
        let radix: Int
    }

    private static let modes = [
        Mode(prefix: 0x01, length: 4, endpoint: 6, weight: 4, radix: 3),
        Mode(prefix: 0x35, length: 6, endpoint: 8, weight: 2, radix: 0),
        Mode(prefix: 0x1d, length: 5, endpoint: 4, weight: 3, radix: 0),
        Mode(prefix: 0x03, length: 5, endpoint: 2, weight: 2, radix: 3),
        Mode(prefix: 0x13, length: 5, endpoint: 3, weight: 2, radix: 5),
        Mode(prefix: 0x0b, length: 5, endpoint: 8, weight: 3, radix: 0),
        Mode(prefix: 0x1b, length: 5, endpoint: 5, weight: 2, radix: 5),
        Mode(prefix: 0x07, length: 5, endpoint: 3, weight: 2, radix: 5),
        Mode(prefix: 0x17, length: 5, endpoint: 0, weight: 0, radix: 0),
        Mode(prefix: 0x0f, length: 5, endpoint: 4, weight: 2, radix: 0),
        Mode(prefix: 0x02, length: 3, endpoint: 4, weight: 4, radix: 3),
        Mode(prefix: 0x00, length: 2, endpoint: 4, weight: 2, radix: 3),
        Mode(prefix: 0x06, length: 3, endpoint: 6, weight: 3, radix: 3),
        Mode(prefix: 0x1f, length: 5, endpoint: 8, weight: 1, radix: 0),
        Mode(prefix: 0x0d, length: 5, endpoint: 8, weight: 2, radix: 0),
        Mode(prefix: 0x05, length: 7, endpoint: 8, weight: 4, radix: 0),
        Mode(prefix: 0x15, length: 6, endpoint: 8, weight: 2, radix: 0),
        Mode(prefix: 0x25, length: 6, endpoint: 8, weight: 2, radix: 0),
        Mode(prefix: 0x09, length: 4, endpoint: 5, weight: 5, radix: 0)
    ]

    private static let prefixes: [Int] = {
        var lookup = [Int](repeating: -1, count: 128)
        for (index, mode) in modes.enumerated() {
            for code in stride(from: mode.prefix, to: 128, by: 1 << mode.length) { lookup[code] = index }
        }
        return lookup
    }()

    private static let twoSubsets: [UInt32] = [
        0x50505050, 0x40404040, 0x01010101, 0x54505040, 0x05151555, 0x55545450,
        0x00010515, 0x01051555, 0x50400000, 0x00000105, 0x55544000, 0x01155555,
        0x00000115, 0x00005555, 0x55555500, 0x00555555, 0x55551501, 0x40545555,
        0x00405054, 0x00004050, 0x15050100, 0x50545555, 0x15050501, 0x00404050,
        0x50545455, 0x14141414, 0x55000055, 0x11111111, 0x00550055, 0x05145041
    ]

    private static let modeSeven: [UInt32] = [
        0x00005500, 0x10101010, 0x00010505, 0x50504000, 0x55005555, 0x04040404,
        0x55555040, 0x50505054, 0x05500005, 0x00005454, 0x15150000, 0x05000005,
        0x00005054, 0x55554000, 0x14555555, 0x01050505, 0x01015555, 0x01051450,
        0x00005455
    ]

    private static let threeSubsets: [UInt32] = [
        0xa5a50000, 0xaa005555, 0xaa000055, 0x0000aa55, 0x25252525, 0x94949494,
        0x58585858, 0x56560202, 0x92929292, 0x55aa0055, 0xa05050a0
    ]

    private struct Bits {
        let bytes: [UInt8]
        let start: Int
        var position: Int

        mutating func read(_ count: Int) -> Int {
            guard count > 0 else { return 0 }
            let index = start + (position >> 3)
            let shift = position & 7
            position += count
            var bits = Int(bytes[index]) >> shift
            if shift + count > 8 { bits |= Int(bytes[index + 1]) << (8 - shift) }
            return bits & ((1 << count) - 1)
        }

        mutating func weight(_ count: Int, anchor: Bool) -> Int {
            let raw = read(anchor ? count - 1 : count)
            let value: Int
            switch count {
            case 1: value = raw * 63
            case 2: value = raw * 21
            case 3: value = raw * 9
            case 4: value = (raw << 2) | (raw >> 2)
            default: value = (raw << 1) | (raw >> 4)
            }
            return value > 32 ? value + 1 : value
        }

        mutating func endpoints(_ count: Int, mode: Mode) -> SIMD32<UInt8> {
            var values = SIMD32<UInt8>()
            if mode.radix != 0 {
                let group = mode.radix == 3 ? 5 : 3
                for start in stride(from: 0, to: count, by: group) {
                    let n = min(group, count - start)
                    var packed = read(mode.radix == 5 ? 7 : n == 5 ? 8 : n == 3 ? 5 : 2)
                    for i in start ..< start + n {
                        values[i] = UInt8(packed % mode.radix)
                        packed /= mode.radix
                    }
                }
            }
            for i in 0 ..< count {
                let bits = read(mode.endpoint)
                if mode.radix == 0 {
                    values[i] = UInt8((bits << (8 - mode.endpoint)) | (bits >> (mode.endpoint * 2 - 8)))
                } else {
                    let high = Int(values[i]), low = bits >> 1
                    let value: Int
                    switch mode.endpoint {
                    case 2: value = high * 93 + low * 278
                    case 3: value = high * 26 + (low << 7) + (low << 1) + (low >> 1)
                    case 4: value = high * 22 + (low << 6) + low
                    case 5: value = high * 6 + (low << 5) + (low >> 3)
                    default: value = high * 5 + (low << 4) + (low >> 4)
                    }
                    let magnitude = UInt8(value >> 2)
                    values[i] = bits & 1 == 0 ? magnitude : 255 - magnitude
                }
            }
            return values
        }
    }

    static func decode(_ bytes: [UInt8], at offset: Int) -> SIMD64<UInt8>? {
        guard offset >= 0, offset <= bytes.count - 16 else { return nil }
        let index = prefixes[Int(bytes[offset] & 127)]
        guard index >= 0 else { return nil }
        let mode = modes[index]
        var bits = Bits(bytes: bytes, start: offset, position: mode.length)
        var pixels = SIMD64<UInt8>(repeating: 255)
        if index == 8 {
            for channel in 0 ..< 4 {
                let value = UInt8(bits.read(8))
                for pixel in 0 ..< 16 { pixels[4 * pixel + channel] = value }
            }
            return pixels
        }

        switch index {
        case 0 ... 7, 18: bits.position += 15
        case 10 ... 12: bits.position += 17
        default: bits.position += 23
        }
        var pattern: UInt32 = 0
        var subsets = 1
        switch index {
        case 3:
            let id = bits.read(4)
            guard id < threeSubsets.count else { return nil }
            pattern = threeSubsets[id]
            subsets = 3
        case 2, 4, 7, 9, 16:
            let table = index == 7 ? modeSeven : twoSubsets
            let id = bits.read(5)
            guard id < table.count else { return nil }
            pattern = table[id]
            subsets = 2
        default: break
        }
        let separate: Int
        switch index {
        case 6, 11, 13: separate = bits.read(2)
        case 17: separate = 3
        default: separate = -1
        }
        let channels = index <= 7 || index == 18 ? 3 : index >= 15 ? 2 : 4
        let endpoints = bits.endpoints(2 * channels * subsets, mode: mode)
        var seen = 0
        for pixel in 0 ..< 16 {
            let subset = Int(pattern & 3)
            pattern >>= 2
            let anchor = seen & (1 << subset) == 0
            seen |= 1 << subset
            let primary = bits.weight(mode.weight, anchor: anchor)
            let secondary = separate >= 0 ? bits.weight(mode.weight, anchor: anchor) : primary
            let base = subset * channels * 2
            for channel in 0 ..< (channels == 3 ? 3 : 4) {
                let pair = base + (channels == 2 ? (channel == 3 ? 2 : 0) : 2 * channel)
                let weight = channel == separate ? secondary : primary
                let a = Int(endpoints[pair]), b = Int(endpoints[pair + 1])
                let sum = a * (64 - weight) + b * weight
                pixels[pixel * 4 + channel] = UInt8((sum * 257 + 32) >> 14)
            }
        }
        return pixels
    }
}
