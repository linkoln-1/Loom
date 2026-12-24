import Foundation
import Loom3D
import LoomUI
import LoomWireBytes
import XCTest
@testable import LoomGLTF

final class GLTFKTX2Tests: XCTestCase {
    private let basis = "KHR_texture_basisu"

    private func solid() -> Data {
        var data = Data([0xAB, 0x4B, 0x54, 0x58, 0x20, 0x32, 0x30, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A])
        let words: [UInt32] = [
            0, 1, 4, 4, 0, 0, 1, 1, 0,
            104, 44, 0, 0, 0, 0, 0, 0,
            160, 0, 16, 0, 16, 0,
            44, 0, 0x0028_0002, 0x0002_01A6, 0x0303, 16, 0, 0x037F_0000, 0, 0, .max,
            0, 0, 0
        ]
        for word in words { LoomWireBytes.append(word, to: &data) }
        let rgba: UInt64 = 0x8032_64C8
        let bits = (rgba << 5) | 0x17
        for i in 0 ..< 16 { data.append(UInt8(truncatingIfNeeded: bits >> (i * 8))) }
        return data
    }

    private func model(_ data: Data, required: Bool, fallback: Bool = false, imageIndex: Int = 0) throws -> Data {
        var writer = GLTFWriter()
        let position = writer.floats([0, 0, 0, 1, 0, 0, 0, 1, 0], type: "VEC3", minMax: true)
        let uv = writer.floats([0, 0, 1, 0, 0, 1], type: "VEC2")
        writer.meshes = [["primitives": [["attributes": ["POSITION": position, "TEXCOORD_0": uv], "material": 0]]]]
        writer.nodes = [["mesh": 0]]
        writer.sceneNodes = [0]
        writer.extensionsUsed = [basis]
        let view = writer.view(data)
        writer.images = [["bufferView": view, "mimeType": "image/ktx2"]]
        var texture: [String: Any] = ["extensions": [basis: ["source": imageIndex]]]
        if fallback {
            let png = try XCTUnwrap(LoomPortablePNG.encodeRGBA(width: 1, height: 1, pixels: [9, 21, 44, 255]))
            writer.images.append(["mimeType": "image/png", "uri": "data:image/png;base64," + Data(png).base64EncodedString()])
            texture["source"] = 1
        }
        writer.textures = [texture]
        let pbr = ["baseColorTexture": ["index": 0], "metallicRoughnessTexture": ["index": 0]]
        writer.materials = [["pbrMetallicRoughness": pbr], ["pbrMetallicRoughness": pbr, "alphaMode": "MASK"]]
        if !required { return writer.glb() }
        var root = writer.document(bufferURI: "data:application/octet-stream;base64," + writer.bin.base64EncodedString())
        root["extensionsRequired"] = [basis]
        return try JSONSerialization.data(withJSONObject: root)
    }

    func testAllNineteenBlockModesMatchBasisUniversal() throws {
        let bytes = [UInt8](try XCTUnwrap(Data(base64Encoded: "4cH1vCTYmC6JLLkocLtxbXVO2tTIyc1lVui4IYHrVnnd4K9zGGg0mbRKcJ37IciEw+Nlps5eilK6W09ivS0y4TMwbV+of5vAGM1rG5lJyBOrHk+BxG4twHZLyiWyOJovO9u3T1BZAcdIo+sZ3waV9mcoJbt0b7+rMt/ihOBa0AJ3c89rAMWa8bf3BRrgoJyEzwzjxalqdUfSd7BCJ2n3oEKz/0CYrpSCM21uyNvB7W0oT3wvp7vV+vuUrJEa1XE3Pgtfd5tPDY9rCPVWsXWYLH/A75q0tuOfdi6cqTScKPANVPK9/1KCirGwpMp2GN0QhaG+EiyGS3cW+0qllmC+VhUjg1mDc4noZz0g0CIKoFdlQAY0kwPdjzEp1sbGVjabaUeeSrnH/AYjvMw1PyIRmQ==")))
        var pixels: [UInt8] = []
        for offset in stride(from: 0, to: bytes.count, by: 16) {
            let block = try XCTUnwrap(GLTFUASTC.decode(bytes, at: offset))
            for i in 0 ..< 64 { pixels.append(block[i]) }
        }
        XCTAssertEqual(LoomInflater.crc32(pixels[...]), 0xE0848A1E)
    }

    func testLinearAndSRGBBaseLevelsMatchBasisUniversal() throws {
        let linear = try XCTUnwrap(Data(base64Encoded: "q0tUWCAyMLsNChoKAAAAAAEAAAAIAAAABAAAAAAAAAAAAAAAAQAAAAEAAAAAAAAAaAAAACwAAACUAAAALAAAAAAAAAAAAAAAAAAAAAAAAADAAAAAAAAAACAAAAAAAAAAIAAAAAAAAAAsAAAAAAAAAAIAKACmAQEAAwMAABAAAAAAAAAAAAB/AwAAAAAAAAAA/////x8AAABLVFh3cml0ZXIAQmFzaXMgVW5pdmVyc2FsIDIuNTAAAAQAAAB/fwAAoJULxoBCAcuR5dDm1DoleqgTrIh4S3wOzTsEa3hve64="))
        let pyramid = try XCTUnwrap(Data(base64Encoded: "q0tUWCAyMLsNChoKAAAAAAEAAAAIAAAACAAAAAAAAAAAAAAAAQAAAAQAAAAAAAAAsAAAACwAAADcAAAAJAAAAAAAAAAAAAAAAAAAAAAAAAAwAQAAAAAAAEAAAAAAAAAAQAAAAAAAAAAgAQAAAAAAABAAAAAAAAAAEAAAAAAAAAAQAQAAAAAAABAAAAAAAAAAEAAAAAAAAAAAAQAAAAAAABAAAAAAAAAAEAAAAAAAAAAsAAAAAAAAAAIAKACmAQIAAwMAABAAAAAAAAAAAAB/AwAAAAAAAAAA/////x8AAABLVFh3cml0ZXIAQmFzaXMgVW5pdmVyc2FsIDIuNTAAANfukpEvZfABAAAAAAAAAAAPggYiUHOV78owzS4BKysrBBG7nOL+YtmBLcR2iLJM9qCVC8aAQgHLkeXQ5tQ6JXqoE6yIeEt8Ds07BGt4b3uumDXNQpoWkBacgZFwQXxMO6CVy3T6DX1QkW1cOh06KfY="))
        let files: [(Data, Int, UInt32, UInt32)] = [(linear, 4, 0x13336E49, 0xF89C4F00), (pyramid, 8, 0x76288055, 0x20690652)]
        for (file, height, alpha, opaque) in files {
            let data = (Data([0]) + file).dropFirst()
            for keep in [true, false] {
                func decode(_ limit: Int) throws -> GLTFPNG.Image {
                    try XCTUnwrap(GLTFKTX2.rgba(data, maxSourcePixels: 8 * height, maxDimension: limit, keepsAlpha: keep))
                }
                let full = try decode(8)
                XCTAssertEqual(full.width, 8)
                XCTAssertEqual(full.height, height)
                XCTAssertEqual(LoomInflater.crc32(full.pixels[...]), keep ? alpha : opaque)
                for limit in [1, 3, 5, 7] {
                    let expected = full.fitted(limit)
                    let reduced = try decode(limit)
                    XCTAssertEqual(reduced.width, expected.width)
                    XCTAssertEqual(reduced.height, expected.height)
                    XCTAssertEqual(reduced.pixels, expected.pixels)
                }
            }
        }
        var invalid = pyramid
        invalid[104] = invalid[80]
        invalid[105] = invalid[81]
        XCTAssertNil(GLTFKTX2.rgba(invalid, maxSourcePixels: 64, maxDimension: 8, keepsAlpha: true))
    }

    func testOrientationAndSwizzleHaveToMatchTheGLTFReader() {
        func texture(_ key: String, _ value: String) -> GLTFPNG.Image? {
            let source = solid()
            var data = source.prefix(148)
            let entry = Array((key + "\0" + value + "\0").utf8)
            LoomWireBytes.append(UInt32(entry.count), to: &data)
            data.append(contentsOf: entry)
            while data.count % 4 != 0 { data.append(0) }
            data[56] = 148
            data[60] = UInt8(data.count - 148)
            while data.count % 16 != 0 { data.append(0) }
            data[80] = UInt8(data.count)
            data.append(source.suffix(16))
            return GLTFKTX2.rgba(data, maxSourcePixels: 16, maxDimension: 4, keepsAlpha: false)
        }
        XCTAssertNotNil(texture("KTXorientation", "rd"))
        XCTAssertNil(texture("KTXorientation", "ru"))
        XCTAssertNotNil(texture("KTXswizzle", "rgba"))
        XCTAssertNil(texture("KTXswizzle", "bgra"))
    }

    func testRequiredImagesRespectTheImportLimits() throws {
        let file = try model(solid(), required: true)
        var options = GLTFImportOptions.standard
        options.maxImageBytes = solid().count - 1
        XCTAssertThrowsError(try GLTFImporter.payload(from: file, options: options))
        options.maxImageBytes += 1
        options.maxSourceImagePixels = 15
        XCTAssertThrowsError(try GLTFImporter.payload(from: file, options: options))
        options.maxSourceImagePixels += 1
        XCTAssertEqual(try GLTFImporter.payload(from: file, options: options).textures.count, 2)
    }

    func testRejectsTruncationBadOffsetsAndReservedBlocks() {
        func decode(_ data: Data, limit: Int = 16) -> GLTFPNG.Image? {
            GLTFKTX2.rgba(data, maxSourcePixels: limit, maxDimension: 4, keepsAlpha: true)
        }
        let good = solid()
        XCTAssertNil(decode(good, limit: 15))
        for n in 0 ..< good.count { XCTAssertNil(decode(good.prefix(n))) }
        for offset in [0, 12, 16, 20, 24, 28, 32, 36, 40, 44, 48, 52, 56, 60, 64, 72, 80, 88, 96, 104, 108, 112, 116, 118, 119, 120, 124, 135, 136, 140] {
            var damaged = good
            damaged[offset] = 255
            XCTAssertNil(decode(damaged), "byte \(offset)")
        }
        for offset in [80, 88, 96] {
            var damaged = good
            for i in offset ..< offset + 8 { damaged[i] = 255 }
            XCTAssertNil(decode(damaged))
        }
        var reserved = good
        reserved[160] = 0x45
        XCTAssertNil(decode(reserved))
        for byte: UInt8 in [0x1D, 0x03, 0x07] {
            reserved[160] = byte
            reserved[162] = 0xFF
            reserved[163] = 0xFF
            XCTAssertNil(decode(reserved))
        }
        XCTAssertNil(GLTFUASTC.decode([], at: .max))
        XCTAssertNil(GLTFUASTC.decode([UInt8](repeating: 0, count: 15), at: 0))
    }

    func testRequiredBasisTexturesKeepTheAlphaAndMetalRoughRules() throws {
        let payload = try GLTFImporter.payload(from: model(solid(), required: true))
        XCTAssertEqual(payload.materials.map(\.texture), [0, 1])
        XCTAssertEqual(payload.textures.map { Array($0.pixels.prefix(4)) }, [[200, 100, 50, 255], [100, 50, 25, 128]])
        XCTAssertEqual(payload.textures.map(\.width), [4, 4])
        XCTAssertEqual(payload.materials[0].roughness, 100 / 255.0, accuracy: 0.001)
        XCTAssertEqual(payload.materials[0].metalness, 50 / 255.0, accuracy: 0.001)
    }

    func testOptionalBasisPrefersTheTextureAndKeepsTheFallback() throws {
        let texture = try GLTFImporter.payload(from: model(solid(), required: false, fallback: true))
        XCTAssertEqual(texture.textures.first?.width, 4)
        var unsupported = solid()
        unsupported[44] = 1
        let fallback = try GLTFImporter.payload(from: model(unsupported, required: false, fallback: true))
        XCTAssertEqual(fallback.textures.map { Array($0.pixels) }, [[9, 21, 44, 255]])
        XCTAssertThrowsError(try GLTFImporter.payload(from: model(unsupported, required: true))) { error in
            guard case GLTFError.unsupported = error else { return XCTFail("unexpected error \(error)") }
        }
        XCTAssertThrowsError(try GLTFImporter.payload(from: model(solid(), required: true, imageIndex: 1)))
    }
}
