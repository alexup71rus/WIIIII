import Foundation
import XCTest
@testable import WIIIII

final class ClipsTests: XCTestCase {
    func testMotionInterpolatesAndHoldsParameterCurves() throws {
        let clip = try MotionClip(data: Data("""
        {
          "Meta": { "Duration": 5 },
          "Curves": [
            { "Target": "Parameter", "Id": "Angle", "Segments": [0, 0, 0, 1, 10, 2, 2, 20, 3, 3, 30, 0, 4, 40] },
            { "Target": "Parameter", "Id": "Constant", "Segments": [0, 2] },
            { "Target": "Model", "Id": "EyeBlink", "Segments": [0, 0, 0, 4, 1] }
          ]
        }
        """.utf8))
        var parameters: [String: Float] = ["Other": 2]

        XCTAssertEqual(clip.duration, 5)
        for (time, value): (Double, Float) in [
            (-1, 0), (0.5, 5), (1, 10), (1.5, 10), (2, 30),
            (2.5, 30), (3, 30), (3.5, 35), (4, 40), (8, 40)
        ] {
            clip.apply(at: time, to: &parameters)
            XCTAssertEqual(parameters["Angle"], value, "Sampling at \(time) seconds")
        }
        clip.apply(at: .nan, to: &parameters)
        XCTAssertEqual(parameters, ["Angle": 40, "Constant": 2, "Other": 2])
    }

    func testUnrestrictedBezierUsesTimeHandles() throws {
        let clip = try bezierClip(restricted: false)
        var parameters: [String: Float] = [:]

        // The time curve is x(t) = t³ and the value curve is y(t) = t.
        clip.apply(at: 0.125, to: &parameters)
        XCTAssertEqual(try XCTUnwrap(parameters["Angle"]), 0.5, accuracy: 0.00001)
    }

    func testRestrictedBezierUsesTimelineProgress() throws {
        let clip = try bezierClip(restricted: true)
        var parameters: [String: Float] = [:]

        clip.apply(at: 0.125, to: &parameters)
        XCTAssertEqual(try XCTUnwrap(parameters["Angle"]), 0.125, accuracy: 0.00001)
    }

    func testMalformedMotionSegmentsThrow() {
        for segments in ["[]", "[0, 0, 1, 0.25, 0]", "[0, 0, 4, 1, 1]", "[1, 0, 0, 0, 1]"] {
            let data = Data("""
            { "Meta": { "Duration": 1 }, "Curves": [
                { "Target": "Parameter", "Id": "Angle", "Segments": \(segments) }
            ] }
            """.utf8)
            XCTAssertThrowsError(try MotionClip(data: data), segments)
        }
        XCTAssertThrowsError(try MotionClip(data: Data("""
        { "Meta": { "Duration": -1 }, "Curves": [] }
        """.utf8)))
    }

    func testExpressionAppliesBlendModesToCurrentParameters() throws {
        let clip = try ExpressionClip(data: Data("""
        {
          "Parameters": [
            { "Id": "Add", "Value": 2, "Blend": "Add" },
            { "Id": "Multiply", "Value": 2, "Blend": "Multiply" },
            { "Id": "Overwrite", "Value": 2, "Blend": "Overwrite" },
            { "Id": "Default", "Value": 2 },
            { "Id": "Fallback", "Value": 2, "Blend": "Custom" },
            { "Id": "New", "Value": 2 }
          ]
        }
        """.utf8))
        var parameters: [String: Float] = [
            "Add": 3, "Multiply": 3, "Overwrite": 3, "Default": 3, "Fallback": 3, "Other": 3
        ]

        clip.apply(to: &parameters)
        XCTAssertEqual(parameters, [
            "Add": 5, "Multiply": 6, "Overwrite": 2, "Default": 5, "Fallback": 5, "New": 2, "Other": 3
        ])
    }

    func testInvalidExpressionValueThrows() {
        XCTAssertThrowsError(try ExpressionClip(data: Data("""
        { "Parameters": [{ "Id": "Angle", "Value": 1e100 }] }
        """.utf8)))
    }

    private func bezierClip(restricted: Bool) throws -> MotionClip {
        try MotionClip(data: Data("""
        {
          "Meta": { "Duration": 1, "AreBeziersRestricted": \(restricted) },
          "Curves": [
            { "Target": "Parameter", "Id": "Angle", "Segments": [0, 0, 1, 0, 0.3333333333, 0, 0.6666666667, 1, 1] }
          ]
        }
        """.utf8))
    }
}
