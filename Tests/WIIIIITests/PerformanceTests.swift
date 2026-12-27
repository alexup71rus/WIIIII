import XCTest
@testable import WIIIII

final class PerformanceTests: XCTestCase {
    func testBuiltInGesturesAnimateTheBundledRigAndReleaseThePose() throws {
        let avatar = try Avatar(Avatar.demo)
        let rig = avatar.rig
        let visibleParameters = [
            "ParamAngleX", "ParamAngleY", "ParamAngleZ", "ParamEyeBallX", "ParamEyeBallY",
            "ParamEyeLOpen", "ParamEyeROpen", "ParamMouthOpenY", "ParamBrowLForm", "ParamBrowRForm"
        ]
        let neutral = visibleParameters.compactMap { rig.defaults[$0] }
        XCTAssertEqual(neutral.count, visibleParameters.count)
        var profiles = Set<[[Float]]>()

        for action in Gesture.allCases {
            avatar.physics?.reset()
            var performance = Performance()
            performance.play(action)
            let pose = performance.frame(for: avatar, delta: 0, idle: false, cursor: nil, face: [:])
            XCTAssertEqual(visibleParameters.compactMap { pose[$0] }, neutral, action.rawValue)
            let profile = (1...9).map { _ in
                let pose = performance.frame(for: avatar, delta: action.duration / 10,
                                             idle: false, cursor: nil, face: [:])
                for (id, value) in pose {
                    XCTAssertTrue(rig.ranges[id]?.contains(value) ?? false, "\(action.rawValue) \(id)")
                }
                return visibleParameters.compactMap { pose[$0] }
            }
            XCTAssertTrue(profile.contains { $0 != neutral }, action.rawValue)
            XCTAssertTrue(profiles.insert(profile).inserted, action.rawValue)
            let settled = performance.frame(for: avatar, delta: action.duration / 5,
                                            idle: false, cursor: nil, face: [:])
            XCTAssertNil(performance.gesture)
            XCTAssertEqual(visibleParameters.compactMap { settled[$0] }, neutral, action.rawValue)
        }
    }

    func testIdleGlanceYieldsToTracking() throws {
        let avatar = try Avatar(Avatar.demo)
        var performance = Performance()
        let glance = performance.frame(for: avatar, delta: 4.5, idle: true, cursor: nil, face: [:])
        XCTAssertLessThan(glance["ParamEyeBallX"] ?? 0, -0.3)

        let cursor = SIMD2<Float>(0.95, -0.6)
        let pointerPose = performance.frame(for: avatar, delta: 0.2, idle: true, cursor: cursor, face: [:])
        XCTAssertGreaterThan(pointerPose["ParamEyeBallX"] ?? 0, 0.7)
        XCTAssertLessThan(pointerPose["ParamEyeBallY"] ?? 0, -0.45)

        let camera: [String: Float] = ["ParamEyeBallX": 0.18, "ParamAngleX": -19, "ParamEyeLOpen": 0.43]
        let trackedPose = performance.frame(for: avatar, delta: 0.2, idle: true, cursor: cursor, face: camera)
        for (key, value) in camera {
            XCTAssertEqual(trackedPose[key], value)
        }
    }

    func testManualPoseDrivesPhysicsAndOverridesItsOutputs() throws {
        let avatar = try Avatar(Avatar.demo)
        var performance = Performance()
        let neutral = performance.frame(for: avatar, delta: 1 / 60, idle: false, cursor: nil, face: [:])
        performance.overrides["ParamAngleZ"] = 25
        performance.overrides["Hair1"] = try XCTUnwrap(avatar.rig.ranges["Hair1"]).upperBound
        var pose = neutral
        for _ in 0..<18 {
            pose = performance.frame(for: avatar, delta: 1 / 60, idle: false, cursor: nil, face: [:])
        }
        XCTAssertEqual(pose["ParamAngleZ"], 25)
        XCTAssertEqual(pose["Hair1"], performance.overrides["Hair1"])
        let hair = try XCTUnwrap(pose["Hair2"])
        let neutralHair = try XCTUnwrap(neutral["Hair2"])
        XCTAssertGreaterThan(abs(hair - neutralHair), 0.01)
    }
}
