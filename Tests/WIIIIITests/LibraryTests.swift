import AppKit
import Metal
import XCTest
@testable import WIIIII

final class LibraryTests: XCTestCase {
    func testResourceDirectoryAndItsParentResolveToSameDemo() throws {
        let directory = BuiltIn.resources
        for root in [directory, directory.deletingLastPathComponent()] {
            let resolved = try XCTUnwrap(BuiltIn.resourceRoot(in: root))
            XCTAssertEqual(resolved.path, directory.path)
            XCTAssertTrue(FileManager.default.fileExists(atPath: resolved.appendingPathComponent("Models.json").path))
        }
    }

    func testGestureGroupsAndSymbols() {
        let actions = Gesture.Group.allCases.flatMap(\.actions)
        XCTAssertEqual(actions.count, 24)
        XCTAssertEqual(Set(actions), Set(Gesture.allCases))
        for action in actions {
            XCTAssertNotNil(NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil), action.symbol)
        }
    }

    func testPhysicsReactsToDanceAndScalesOnce() throws {
        for (item, expectedGroups, id) in [(BuiltIn.arch, 3, "Hair1"), (.radium, 12, "Param17"), (.puer, 7, "Param24")] {
            if item != .arch && !item.installed { continue }
            let avatar = try Avatar(item.manifest)
            XCTAssertTrue(avatar.warnings.isEmpty)
            XCTAssertEqual(avatar.physics?.groupCount, expectedGroups)
            XCTAssertEqual(avatar.name, item.name)
            XCTAssertNotNil(NSImage(contentsOf: item.preview))
            let base = try XCTUnwrap(avatar.rig.defaults[id])
            func samples(_ strength: Float) -> [Float] {
                avatar.physics?.reset()
                var performance = Performance()
                performance.play(.dance)
                return (0..<180).map { _ in
                    let pose = performance.frame(for: avatar, delta: 1/60, idle: false, cursor: nil,
                                                 face: [:], physicsStrength: strength)
                    return (pose[id] ?? base) - base
                }
            }
            let full = samples(1)
            XCTAssertGreaterThan(full.map { abs($0) }.max() ?? 0, 0.05, item.name)
            XCTAssertTrue(samples(0).allSatisfy { $0 == 0 })
            for (a, b) in zip(full, samples(0.5)) {
                XCTAssertEqual(a * 0.5, b, accuracy: 0.0001)
            }
        }
    }

    @MainActor func testSwitchWhileRunningAndRestoreSavedPhysics() async throws {
        try XCTSkipUnless(BuiltIn.extras.allSatisfy(\.installed), "Optional model pack is missing")
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No Metal device") }
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = #"{"zoom":1.4,"fps":60,"idle":true,"follow":false,"height":480,"clickThrough":true}"#
        defaults.set(Data(old.utf8), forKey: "studio")
        let studio = try Studio(store: defaults)
        defer { studio.stop() }
        XCTAssertEqual(studio.preferences.fps, 60)
        XCTAssertEqual(studio.preferences.zoom, 1.4)
        studio.start()
        @MainActor func send(_ verb: String, _ arg: String) throws -> Bool {
            let data = Commands.handle(try JSONEncoder().encode([verb,arg]), studio: studio)
            return try XCTUnwrap((JSONSerialization.jsonObject(with: data) as? [String: Any])?["ok"] as? Bool)
        }
        studio.expression = "Mouse.exp3.json"
        studio.play(.wink)
        XCTAssertTrue(try send("model", "radium"))
        XCTAssertNil(studio.performance.gesture)
        XCTAssertEqual(studio.expression, "")
        XCTAssertTrue(studio.running)
        XCTAssertTrue(try send("physics", "135"))
        XCTAssertFalse(try send("physics", "201"))
        XCTAssertEqual(studio.physicsStrength, 1.35)
        XCTAssertTrue(try send("model", "puer"))
        XCTAssertTrue(try send("physics", "0"))
        XCTAssertFalse(try send("model", "/untrusted/path"))
        XCTAssertEqual(studio.avatar.builtIn, .puer)
        XCTAssertNil(studio.preferences.recent)
        studio.stop()
        let reopened = try Studio(store: defaults)
        XCTAssertEqual(reopened.avatar.builtIn, .puer)
        XCTAssertEqual(reopened.physicsStrength, 0)
        reopened.load(BuiltIn.radium.manifest)
        XCTAssertEqual(reopened.physicsStrength, 1.35)
        reopened.load(Avatar.demo)
        XCTAssertEqual(reopened.physicsStrength, 1)
    }
}
