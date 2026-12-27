import XCTest
@testable import WIIIII

final class ModelPackTests: XCTestCase {
    func testInvalidDownloadPreservesPreviousFiles() throws {
        let catalog = try XCTUnwrap(ModelPack.catalog["radium"])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let destination = root.appendingPathComponent("models")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let marker = destination.appendingPathComponent("existing")
        try Data([1]).write(to: marker)
        let archive = root.appendingPathComponent("wrong.zip")
        try Data(count: XCTUnwrap(catalog.bytes)).write(to: archive)
        XCTAssertThrowsError(try catalog.install(.radium, archive, into: destination))
        XCTAssertEqual(try Data(contentsOf: marker), Data([1]))
    }

    func testReleasePack() throws {
        guard let input = ProcessInfo.processInfo.environment["WIIIII_PACKS"] else {
            throw XCTSkip("Set WIIIII_PACKS to test the optional release archives")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("models")
        for item in BuiltIn.extras {
            let pack = try XCTUnwrap(ModelPack.catalog[item.id])
            let file = URL(fileURLWithPath: input).appendingPathComponent(try XCTUnwrap(pack.url?.lastPathComponent))
            try pack.install(item, file, into: folder)
            XCTAssertTrue(item.available(in: folder))
        }
        XCTAssertTrue(BuiltIn.extras.allSatisfy { $0.available(in: folder) })
    }
}
