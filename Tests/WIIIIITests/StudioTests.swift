import AppKit
import Metal
import XCTest
@testable import WIIIII

final class StudioTests: XCTestCase {
    @MainActor func testImportControlsAndPersistence() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No Metal device") }
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: temp)
        }
        try FileManager.default.copyItem(at: Avatar.demo.deletingLastPathComponent(), to: temp)
        let custom = temp.appendingPathComponent("Мой аватар.model3.json")
        try FileManager.default.moveItem(at: temp.appendingPathComponent(Avatar.demo.lastPathComponent), to: custom)
        let studio = try Studio(store: defaults)
        defer { studio.stop() }
        studio.load(temp)
        XCTAssertNil(studio.error)
        XCTAssertEqual(studio.avatar.name, "Мой аватар")
        studio.load(temp.appendingPathComponent("bad.model3.json"))
        XCTAssertNotNil(studio.error)
        XCTAssertEqual(studio.avatar.name, "Мой аватар")
        studio.preferences.zoom = 1.65
        studio.preferences.fps = 24
        studio.preferences.follow = false

        @MainActor func send(_ args: String...) throws -> [String: Any] {
            let response = Commands.handle(try JSONEncoder().encode(args), studio: studio)
            return try XCTUnwrap(try JSONSerialization.jsonObject(with: response) as? [String: Any])
        }

        XCTAssertEqual(try send("overlay", "on")["ok"] as? Bool, true)
        XCTAssertTrue(studio.running)
        XCTAssertTrue(studio.onDesktop)
        XCTAssertEqual(try send("wink")["ok"] as? Bool, true)
        XCTAssertEqual(studio.performance.gesture, .wink)
        XCTAssertEqual(try send("motion", "Hello 1")["ok"] as? Bool, true)
        XCTAssertEqual(studio.performance.motion, "Hello 1")
        XCTAssertEqual(try send("expression", "Mouse.exp3.json")["ok"] as? Bool, true)
        XCTAssertEqual(try send("params", #"{"ParamAngleX":17}"#)["ok"] as? Bool, true)
        XCTAssertEqual(studio.pose["ParamAngleX"], 17)
        XCTAssertEqual(studio.pose["MouseToggle"], 1)
        XCTAssertEqual(try send("params", #"{"ParamAngleX":1,"ParamAngleY":55}"#)["ok"] as? Bool, false)
        XCTAssertEqual(studio.performance.overrides["ParamAngleX"], 17)
        XCTAssertEqual(try send("stop")["ok"] as? Bool, true)
        XCTAssertFalse(studio.running)
        XCTAssertFalse(studio.tracker.active)
        XCTAssertFalse(studio.onDesktop)
        XCTAssertEqual(studio.pose, studio.avatar.rig.defaults)
        XCTAssertEqual(try send("start")["ok"] as? Bool, true)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertGreaterThan(studio.pose["ParamBreath"] ?? 0, 0)
        studio.stop()
        let restored = try Studio(store: XCTUnwrap(UserDefaults(suiteName: suite)))
        XCTAssertEqual(restored.avatar.name, "Мой аватар")
        XCTAssertEqual(restored.preferences.fps, 24)
        XCTAssertFalse(restored.preferences.follow)
        XCTAssertEqual(restored.preferences.zoom, 1.65)
        XCTAssertFalse(restored.tracker.active)
        XCTAssertEqual(restored.preferences.recent?.count, 1)
        let path = try XCTUnwrap(restored.preferences.recent?.first)
        restored.forget(path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
        XCTAssertEqual(restored.avatar.builtIn, .arch)
        XCTAssertEqual(restored.preferences.recent, [])
        restored.load(custom)
        try FileManager.default.removeItem(at: custom)
        let fallback = try Studio(store: defaults)
        XCTAssertEqual(fallback.avatar.name, "Arch-chan")
        XCTAssertNotNil(fallback.error)
    }
}
