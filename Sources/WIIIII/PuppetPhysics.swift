import Foundation

/// A damped, length-constrained pendulum chain for each physics setting.
final class PuppetPhysics {
    private typealias Vector = SIMD2<Double>
    private static let up = Vector(0, 1)
    private static let limit = 1_000_000.0

    private enum Axis: String, Decodable {
        case x = "X", y = "Y", angle = "Angle", unsupported

        init(from decoder: Decoder) throws {
            let name = try decoder.singleValueContainer().decode(String.self)
            self = Axis(rawValue: name) ?? .unsupported
        }
    }

    private struct Parameter: Decodable {
        let target: String
        let id: String
    }

    private struct Input: Decodable {
        let source: Parameter
        let weight: Double
        let type: Axis
        let reflect: Bool
    }

    private struct Output: Decodable {
        let destination: Parameter
        let vertexIndex: Int
        let scale: Double
        let weight: Double
        let type: Axis
        let reflect: Bool
    }

    private struct Point: Decodable {
        let x: Double
        let y: Double

        var vector: Vector {
            Vector(PuppetPhysics.bounded(x), PuppetPhysics.bounded(y))
        }
    }

    private struct Vertex: Decodable {
        let position: Point
        let mobility: Double
        let delay: Double
        let acceleration: Double
        let radius: Double
    }

    private struct Interval: Decodable {
        let minimum: Double
        let `default`: Double
        let maximum: Double

        func map(_ value: Double, neutral: Double, range: ClosedRange<Double>) -> Double {
            let lower = PuppetPhysics.bounded(minimum)
            let upper = max(lower, PuppetPhysics.bounded(maximum))
            let center = min(upper, max(lower, PuppetPhysics.bounded(`default`)))
            let span = value < neutral ? neutral - range.lowerBound : range.upperBound - neutral
            guard span > 0 else { return center }
            let target = value < neutral ? lower : upper
            return center + (target - center) * abs(value - neutral) / span
        }
    }

    private struct Normalization: Decodable {
        let position: Interval
        let angle: Interval
    }

    private struct Setting: Decodable {
        let input: [Input]
        let output: [Output]
        let vertices: [Vertex]
        let normalization: Normalization
    }

    private struct Document: Decodable {
        struct Meta: Decodable {
            struct Forces: Decodable {
                let gravity: Point
                let wind: Point
            }

            let effectiveForces: Forces?
        }

        let version: Int
        let meta: Meta?
        let physicsSettings: [Setting]
    }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private struct Link {
        let direction: Vector
        let length: Double
        let restoringAcceleration: Double
        let drag: Double

        init(start: Vertex, end: Vertex) {
            let difference = end.position.vector - start.position.vector
            direction = PuppetPhysics.direction(difference, fallback: PuppetPhysics.up)
            length = end.radius > 0
                ? min(PuppetPhysics.limit, end.radius)
                : hypot(difference.x, difference.y)
            restoringAcceleration = 70 * min(4, max(0, end.acceleration)) * length
            let mobility = min(1, max(0, end.mobility))
            let delay = min(4, max(0, end.delay))
            drag = 2 + 8 * (1 - mobility) / (0.25 + delay)
        }
    }

    private struct Chain {
        let setting: Setting
        let links: [Link]
        let rest: [Vector]
        var positions: [Vector]
        var velocities: [Vector]

        init(_ setting: Setting) {
            self.setting = setting
            links = zip(setting.vertices, setting.vertices.dropFirst()).map(Link.init)
            var positions = [Vector.zero]
            for link in links {
                positions.append(positions[positions.count - 1] + link.direction * link.length)
            }
            rest = positions
            self.positions = positions
            velocities = Array(repeating: .zero, count: positions.count)
        }

        mutating func step(anchor: Vector, tilt: Double, gravity: Vector, wind: Vector, delta: Double) {
            positions[0] = anchor
            let gravityRotation = atan2(gravity.x, -gravity.y) + tilt
            let gravityStrength = min(4, hypot(gravity.x, gravity.y))
            for (index, link) in links.enumerated() {
                let previous = positions[index + 1]
                let restDirection = PuppetPhysics.rotate(link.direction, by: gravityRotation)
                let acceleration = restDirection * (link.restoringAcceleration * gravityStrength) + wind
                let prediction = previous + velocities[index + 1] * delta + acceleration * (delta * delta)
                let parent = positions[index]
                let direction = PuppetPhysics.direction(prediction - parent, fallback: restDirection)
                let position = parent + direction * link.length
                positions[index + 1] = position
                velocities[index + 1] = (position - previous) * (exp(-link.drag * delta) / delta)
            }
        }

        mutating func reset() {
            positions = rest
            velocities = Array(repeating: .zero, count: rest.count)
        }
    }

    private let defaults: [String: Float]
    private let gravity: Vector
    private let wind: Vector
    private var chains: [Chain]
    private let outputIDs: Set<String>
    var groupCount: Int { chains.count }

    init(data: Data, defaults: [String: Float] = [:]) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .custom { keys in
            let key = keys[keys.count - 1].stringValue
            return Key(stringValue: key.prefix(1).lowercased() + key.dropFirst())
        }
        let document = try decoder.decode(Document.self, from: data)
        guard document.version == 3 else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Expected version 3 physics data"))
        }
        self.defaults = defaults
        gravity = document.meta?.effectiveForces?.gravity.vector ?? Vector(0, -1)
        wind = document.meta?.effectiveForces?.wind.vector ?? .zero
        let usable = document.physicsSettings.filter { $0.vertices.count > 1 && !$0.output.isEmpty }
        chains = usable.map(Chain.init)
        outputIDs = Set(usable.flatMap { $0.output.map { $0.destination.id } })
    }

    /// The caller supplies parameter values composed for this frame, before physics.
    func apply(delta: Double, parameters: inout [String: Float], ranges: [String: ClosedRange<Float>],
               strength: Float = 1) {
        guard delta.isFinite, delta >= 0.000001, strength.isFinite, strength > 0 else { return }
        let base = strength == 1 ? [:] : parameters
        let duration = min(delta, 0.05)
        let steps = Int(ceil(duration * 120))
        let stepDuration = duration / Double(steps)

        for index in chains.indices {
            let input = readInputs(chains[index].setting, parameters: parameters, ranges: ranges)
            let anchor = chains[index].positions[0]
            let target = Self.rotate(input.offset, by: input.tilt)
            for step in 1...steps {
                let position = anchor + (target - anchor) * (Double(step) / Double(steps))
                chains[index].step(anchor: position, tilt: input.tilt, gravity: gravity, wind: wind, delta: stepDuration)
            }
            writeOutputs(chains[index], parameters: &parameters, ranges: ranges)
        }

        // Scale once after the whole simulation. Several chains can share an output.
        guard strength != 1 else { return }
        for id in outputIDs {
            guard let limits = ranges[id], let value = parameters[id] else { continue }
            let start = base[id] ?? defaults[id] ?? 0
            let scaled = start + (value - start) * strength
            parameters[id] = min(limits.upperBound, max(limits.lowerBound, scaled))
        }
    }

    func reset() {
        for index in chains.indices {
            chains[index].reset()
        }
    }

    private func readInputs(
        _ setting: Setting, parameters: [String: Float], ranges: [String: ClosedRange<Float>]
    ) -> (offset: Vector, tilt: Double) {
        var offset = Vector.zero
        var tilt = 0.0
        for input in setting.input where input.source.target == "Parameter" {
            let id = input.source.id
            guard let range = ranges[id], range.lowerBound.isFinite, range.upperBound.isFinite else { continue }
            let limits = Double(range.lowerBound)...Double(range.upperBound)
            let neutral = baseline(id, range: limits)
            let value = clamped(parameters[id], range: limits) ?? neutral
            let interval = input.type == .angle ? setting.normalization.angle : setting.normalization.position
            // Physics3 uses inverted input coordinates unless Reflect is set.
            let weighted = interval.map(value, neutral: neutral, range: limits)
                * Self.weight(input.weight) * (input.reflect ? 1 : -1)
            switch input.type {
            case .x: offset.x += weighted
            case .y: offset.y += weighted
            case .angle: tilt += weighted
            case .unsupported: continue
            }
        }
        return (Vector(Self.bounded(offset.x), Self.bounded(offset.y)), tilt.truncatingRemainder(dividingBy: 360) * .pi / 180)
    }

    private func writeOutputs(
        _ chain: Chain, parameters: inout [String: Float], ranges: [String: ClosedRange<Float>]
    ) {
        for output in chain.setting.output where output.destination.target == "Parameter" {
            let id = output.destination.id
            let index = output.vertexIndex
            let weight = Self.weight(output.weight)
            guard index > 0, index < chain.positions.count, weight > 0,
                  let range = ranges[id], range.lowerBound.isFinite, range.upperBound.isFinite else { continue }
            let link = chain.positions[index] - chain.positions[index - 1]
            let value: Double
            switch output.type {
            case .x: value = link.x
            case .y: value = link.y
            case .angle:
                let reference = index == 1
                    ? Self.direction(-gravity, fallback: Self.up)
                    : chain.positions[index - 1] - chain.positions[index - 2]
                let cross = reference.x * link.y - reference.y * link.x
                let dot = reference.x * link.x + reference.y * link.y
                value = atan2(cross, dot)
            case .unsupported: continue
            }
            let limits = Double(range.lowerBound)...Double(range.upperBound)
            let target = value * Self.bounded(output.scale) * (output.reflect ? -1 : 1)
            let clampedTarget = min(limits.upperBound, max(limits.lowerBound, target))
            let base = clamped(parameters[id], range: limits) ?? baseline(id, range: limits)
            parameters[id] = Float(min(limits.upperBound, max(limits.lowerBound, base + (clampedTarget - base) * weight)))
        }
    }

    private func baseline(_ id: String, range: ClosedRange<Double>) -> Double {
        clamped(defaults[id], range: range) ?? (range.lowerBound + range.upperBound) / 2
    }

    private func clamped(_ value: Float?, range: ClosedRange<Double>) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(range.upperBound, max(range.lowerBound, Double(value)))
    }

    private static func bounded(_ value: Double) -> Double {
        min(limit, max(-limit, value))
    }

    private static func weight(_ value: Double) -> Double {
        min(100, max(0, value)) / 100
    }

    private static func direction(_ vector: Vector, fallback: Vector) -> Vector {
        let magnitude = hypot(vector.x, vector.y)
        return magnitude > 0.000001 ? vector / magnitude : fallback
    }

    private static func rotate(_ vector: Vector, by angle: Double) -> Vector {
        let sine = sin(angle)
        let cosine = cos(angle)
        return Vector(vector.x * cosine - vector.y * sine, vector.x * sine + vector.y * cosine)
    }
}
