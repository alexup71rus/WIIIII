import XCTest
import Metal
@testable import WIIIII

final class AvatarTests: XCTestCase {
    func testDemoAndLinkedFiles() throws {
        let avatar = try Avatar(Avatar.demo.deletingLastPathComponent())
        XCTAssertEqual(avatar.name, "Arch-chan")
        XCTAssertEqual(avatar.rig.ranges["ParamAngleX"], -30...30)
        XCTAssertNotNil(avatar.physics)
        XCTAssertTrue(avatar.warnings.isEmpty)
        var pose = avatar.rig.defaults
        try XCTUnwrap(avatar.expressions["Mouse.exp3.json"]).apply(to: &pose)
        XCTAssertEqual(pose["MouseToggle"], 1)
        XCTAssertThrowsError(try Rig(data: Data(repeating: 0, count: 1024)))
    }

    func testExportBoundaryAndMissingAssets() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = dir.appendingPathComponent("Model")
        try FileManager.default.createDirectory(at: model, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let outside = dir.appendingPathComponent("other.png")
        try Data().write(to: outside)
        try FileManager.default.createSymbolicLink(at: model.appendingPathComponent("alias"), withDestinationURL: outside)
        for file in ["missing.png", "../other.png", "alias", "https://example.com/image.png"] {
            XCTAssertThrowsError(try Avatar.asset(file, in: model))
        }
        try Data().write(to: model.appendingPathComponent("1.model3.json"))
        try Data().write(to: model.appendingPathComponent("2.model3.json"))
        XCTAssertThrowsError(try Avatar.manifest(at: model))
        XCTAssertThrowsError(try Avatar(model.appendingPathComponent("1.model3.json")))
    }

    func testRenderedPoseChanges() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No Metal device") }
        let avatar = try Avatar(Avatar.demo)
        let painter = try Painter()
        let scene = try Scene(avatar, painter: painter)
        let w = 512, h = 768
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        spec.usage = .renderTarget
        spec.storageMode = .shared
        let target = try XCTUnwrap(painter.device.makeTexture(descriptor: spec))
        let mask = try XCTUnwrap(scene.makeMask(width: w, height: h))
        func render() throws -> [UInt32] {
            let frame = try XCTUnwrap(scene.encode(to: target, mask: mask, zoom: 1))
            frame.commit()
            frame.waitUntilCompleted()
            XCTAssertNil(frame.error)
            var pixels = [UInt32](repeating: 0, count: w*h)
            target.getBytes(&pixels, bytesPerRow: w*4, from: MTLRegionMake2D(0,0,w,h), mipmapLevel: 0)
            return pixels
        }
        let first = try render()
        XCTAssertGreaterThan(first.filter { $0 >> 24 > 200 }.count, 15000)
        XCTAssertEqual(first[0], 0)
        avatar.rig.update(["ParamAngleX": 25, "ParamMouthOpenY": 1])
        let second = try render()
        XCTAssertGreaterThan(zip(first,second).filter { $0 != $1 }.count, 500)
    }
}
