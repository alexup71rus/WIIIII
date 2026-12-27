@testable import WIIIII
import Foundation
import XCTest

final class PuppetPhysicsTests: XCTestCase {
    func testHorizontalInputMovesChainAndResetRestoresNeutral() throws {
        let physics = try PuppetPhysics(data: fixture())
        let ranges: [String: ClosedRange<Float>] = ["Drive": -1...1, "Result": -1...1]
        var parameters: [String: Float] = ["Drive": 0, "Result": 0]

        physics.apply(delta: 1 / 60, parameters: &parameters, ranges: ranges)
        XCTAssertEqual(parameters["Result"] ?? .nan, 0, accuracy: 0.00001)

        parameters["Drive"] = 1
        physics.apply(delta: 1 / 60, parameters: &parameters, ranges: ranges)
        XCTAssertLessThan(parameters["Result"] ?? .nan, -0.05)

        parameters["Drive"] = 0
        physics.reset()
        physics.apply(delta: 1 / 60, parameters: &parameters, ranges: ranges)
        XCTAssertEqual(parameters["Result"] ?? .nan, 0, accuracy: 0.00001)
    }

    func testAngleInputUsesModelDefaultAndOutputReflection() throws {
        let physics = try PuppetPhysics(
            data: fixture(inputType: "Angle", reflectOutput: true),
            defaults: ["Drive": 0]
        )
        let ranges: [String: ClosedRange<Float>] = ["Drive": 0...1, "Result": -1...1]
        var parameters: [String: Float] = ["Drive": 0, "Result": 0]

        physics.apply(delta: 1 / 60, parameters: &parameters, ranges: ranges)
        XCTAssertEqual(parameters["Result"] ?? .nan, 0, accuracy: 0.00001)

        parameters["Drive"] = 1
        for _ in 0..<12 {
            physics.apply(delta: 1 / 60, parameters: &parameters, ranges: ranges)
        }
        XCTAssertGreaterThan(parameters["Result"] ?? .nan, 0.05)
    }

    func testOutputClampsBeforeBlendingAndIgnoresInvalidVertex() throws {
        let physics = try PuppetPhysics(data: fixture(outputType: "Y", outputWeight: 50))
        var parameters: [String: Float] = ["Result": -0.5]
        let ranges: [String: ClosedRange<Float>] = ["Result": -1...1]
        physics.apply(delta: .greatestFiniteMagnitude, parameters: &parameters, ranges: ranges)
        XCTAssertEqual(parameters["Result"] ?? .nan, 0.25, accuracy: 0.00001)

        let invalid = try PuppetPhysics(data: fixture(outputVertex: 3))
        invalid.apply(delta: 1 / 60, parameters: &parameters, ranges: ranges)
        XCTAssertEqual(parameters["Result"] ?? .nan, 0.25, accuracy: 0.00001)
    }

    private func fixture(
        inputType: String = "X", outputType: String = "Angle", reflectOutput: Bool = false,
        outputWeight: Int = 100, outputVertex: Int = 1
    ) -> Data {
        Data("""
        {
          "Version": 3,
          "PhysicsSettings": [{
            "Input": [{
              "Source": {"Target": "Parameter", "Id": "Drive"},
              "Weight": 100, "Type": "\(inputType)", "Reflect": false
            }],
            "Output": [{
              "Destination": {"Target": "Parameter", "Id": "Result"},
              "VertexIndex": \(outputVertex), "Scale": 1, "Weight": \(outputWeight),
              "Type": "\(outputType)", "Reflect": \(reflectOutput)
            }],
            "Vertices": [
              {"Position": {"X": 0, "Y": 0}, "Mobility": 1, "Delay": 1, "Acceleration": 1, "Radius": 0},
              {"Position": {"X": 0, "Y": 8}, "Mobility": 0.9, "Delay": 1, "Acceleration": 1, "Radius": 8}
            ],
            "Normalization": {
              "Position": {"Minimum": -10, "Default": 0, "Maximum": 10},
              "Angle": {"Minimum": -30, "Default": 0, "Maximum": 30}
            }
          }]
        }
        """.utf8)
    }
}
