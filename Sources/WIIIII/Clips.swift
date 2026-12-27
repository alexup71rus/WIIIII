import Foundation

enum ClipError: LocalizedError {
    case invalidDuration
    case invalidCurve(String)
    case invalidExpressionParameter(String)

    var errorDescription: String? {
        switch self {
        case .invalidDuration: return "Invalid Live2D motion duration."
        case .invalidCurve(let id): return "Invalid Live2D motion curve for \(id)."
        case .invalidExpressionParameter(let id): return "Invalid Live2D expression parameter \(id)."
        }
    }
}

struct MotionClip {
    let duration: Double
    private let curves: [Curve]
    private let restrictedBezier: Bool

    init(data: Data) throws {
        let file = try JSONDecoder().decode(MotionFile.self, from: data)
        guard file.meta.duration.isFinite, file.meta.duration >= 0 else {
            throw ClipError.invalidDuration
        }
        duration = file.meta.duration
        restrictedBezier = file.meta.restrictedBezier ?? false
        curves = try file.curves.filter { $0.target == "Parameter" }.map {
            try Curve(id: $0.id, values: $0.segments)
        }
    }

    func apply(at seconds: Double, to parameters: inout [String: Float]) {
        guard seconds.isFinite else { return }
        let time = min(max(seconds, 0), duration)
        for curve in curves {
            parameters[curve.id] = curve.sample(at: time, restrictedBezier: restrictedBezier)
        }
    }

    private struct MotionFile: Decodable {
        struct Meta: Decodable {
            let duration: Double
            let restrictedBezier: Bool?

            enum CodingKeys: String, CodingKey {
                case duration = "Duration"
                case restrictedBezier = "AreBeziersRestricted"
            }
        }

        struct Record: Decodable {
            let target: String
            let id: String
            let segments: [Double]

            enum CodingKeys: String, CodingKey {
                case target = "Target"
                case id = "Id"
                case segments = "Segments"
            }
        }

        let meta: Meta
        let curves: [Record]

        enum CodingKeys: String, CodingKey {
            case meta = "Meta"
            case curves = "Curves"
        }
    }

    private struct Point {
        let time: Double
        let value: Double
    }

    private struct Segment {
        enum Interpolation {
            case linear
            case bezier(Point, Point)
            case stepped
            case inverseStepped
        }

        let start: Point
        let end: Point
        let interpolation: Interpolation

        func sample(at time: Double, restrictedBezier: Bool) -> Float {
            switch interpolation {
            case .linear:
                let progress = (time - start.time) / (end.time - start.time)
                return Float(start.value + (end.value - start.value) * progress)
            case .bezier(let first, let second):
                let progress = restrictedBezier
                    ? (time - start.time) / (end.time - start.time)
                    : bezierProgress(at: time, firstTime: first.time, secondTime: second.time)
                return Float(cubic(start.value, first.value, second.value, end.value, at: progress))
            case .stepped:
                return Float(start.value)
            case .inverseStepped:
                return Float(end.value)
            }
        }

        private func bezierProgress(at time: Double, firstTime: Double, secondTime: Double) -> Double {
            if time == start.time { return 0 }

            // Unrestricted handles change timing. Invert x(t) before evaluating y(t).
            var lower = 0.0
            var upper = 1.0
            for _ in 0..<32 {
                let middle = (lower + upper) / 2
                let sample = cubic(start.time, firstTime, secondTime, end.time, at: middle)
                if sample == time { return middle }
                if sample < time {
                    lower = middle
                } else {
                    upper = middle
                }
            }
            return (lower + upper) / 2
        }

        private func cubic(_ start: Double, _ first: Double, _ second: Double, _ end: Double, at t: Double) -> Double {
            let remaining = 1 - t
            let startWeight = remaining * remaining * remaining
            let firstWeight = 3 * remaining * remaining * t
            let secondWeight = 3 * remaining * t * t
            let endWeight = t * t * t
            return startWeight * start + firstWeight * first + secondWeight * second + endWeight * end
        }
    }

    private struct Curve {
        let id: String
        let initial: Point
        let segments: [Segment]

        init(id: String, values: [Double]) throws {
            let invalid = ClipError.invalidCurve(id)
            guard !id.isEmpty, values.count >= 2,
                  values.allSatisfy({ Float($0).isFinite }), values[0] >= 0 else {
                throw invalid
            }

            self.id = id
            initial = Point(time: values[0], value: values[1])
            var start = initial
            var segments: [Segment] = []
            var index = 2
            while index < values.count {
                let interpolation: Segment.Interpolation
                let endIndex: Int
                switch values[index] {
                case 0:
                    interpolation = .linear
                    endIndex = index + 1
                case 1:
                    guard values.count - index >= 7 else { throw invalid }
                    let first = Point(time: values[index + 1], value: values[index + 2])
                    let second = Point(time: values[index + 3], value: values[index + 4])
                    interpolation = .bezier(first, second)
                    endIndex = index + 5
                case 2:
                    interpolation = .stepped
                    endIndex = index + 1
                case 3:
                    interpolation = .inverseStepped
                    endIndex = index + 1
                default:
                    throw invalid
                }

                guard values.count - endIndex >= 2 else { throw invalid }
                let end = Point(time: values[endIndex], value: values[endIndex + 1])
                guard end.time > start.time else { throw invalid }
                segments.append(Segment(start: start, end: end, interpolation: interpolation))
                start = end
                index = endIndex + 2
            }
            self.segments = segments
        }

        func sample(at time: Double, restrictedBezier: Bool) -> Float {
            guard time >= initial.time, let last = segments.last else { return Float(initial.value) }
            if time >= last.end.time { return Float(last.end.value) }

            // At a shared key time, Cubism evaluates the segment beginning there.
            var lower = 0
            var upper = segments.count - 1
            while lower < upper {
                let middle = lower + (upper - lower) / 2
                if time < segments[middle].end.time {
                    upper = middle
                } else {
                    lower = middle + 1
                }
            }
            return segments[lower].sample(at: time, restrictedBezier: restrictedBezier)
        }
    }
}

struct ExpressionClip {
    private let changes: [Change]

    init(data: Data) throws {
        let file = try JSONDecoder().decode(ExpressionFile.self, from: data)
        for change in file.parameters where change.id.isEmpty || !change.value.isFinite {
            throw ClipError.invalidExpressionParameter(change.id)
        }
        changes = file.parameters
    }

    func apply(to parameters: inout [String: Float]) {
        for change in changes {
            let current = parameters[change.id, default: 0]
            let value: Float
            switch change.blend {
            case "Multiply": value = current * change.value
            case "Overwrite": value = change.value
            default: value = current + change.value
            }
            if value.isFinite {
                parameters[change.id] = value
            }
        }
    }

    private struct Change: Decodable {
        let id: String
        let value: Float
        let blend: String?

        enum CodingKeys: String, CodingKey {
            case id = "Id"
            case value = "Value"
            case blend = "Blend"
        }
    }

    private struct ExpressionFile: Decodable {
        let parameters: [Change]

        enum CodingKeys: String, CodingKey {
            case parameters = "Parameters"
        }
    }
}
