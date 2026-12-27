import Foundation

enum Gesture: String, CaseIterable {
    case nod, shake, wink, smile, surprise, talk
    case bow, scan, peek, listen, ponder, laugh, yawn, doze, sigh, frown, scoff, doubleTake

    case dance, sway, stretch, cheer, shy, bounce

    enum Group: String, CaseIterable {
        case main = "База", body = "Тело", glance = "Взгляд", mood = "Эмоции"

        var actions: [Gesture] {
            switch self {
            case .main: [.nod, .shake, .wink, .smile, .surprise, .talk]
            case .body: [.dance, .sway, .stretch, .cheer, .shy, .bounce]
            case .glance: [.scan, .peek, .listen, .ponder, .doubleTake, .bow]
            case .mood: [.laugh, .yawn, .doze, .sigh, .frown, .scoff]
            }
        }
    }

    var title: String {
        switch self {
        case .nod: "Кивок"
        case .shake: "Отрицание"
        case .wink: "Подмигнуть"
        case .smile: "Улыбка"
        case .surprise: "Удивление"
        case .talk: "Речь"
        case .bow: "Поклон"
        case .scan: "Осмотреться"
        case .peek: "Подглядеть"
        case .listen: "Вслушаться"
        case .ponder: "Задуматься"
        case .laugh: "Смех"
        case .yawn: "Зевок"
        case .doze: "Задремать"
        case .sigh: "Вздох"
        case .frown: "Нахмуриться"
        case .scoff: "Усмехнуться"
        case .doubleTake: "Оглянуться"
        case .dance: "Танец"
        case .sway: "Покачаться"
        case .stretch: "Потянуться"
        case .cheer: "Восторг"
        case .shy: "Смутиться"
        case .bounce: "В такт"
        }
    }

    var symbol: String {
        switch self {
        case .nod: "arrow.up.and.down"
        case .shake: "arrow.left.and.right"
        case .wink: "eye"
        case .smile: "face.smiling"
        case .surprise: "sparkles"
        case .talk: "waveform"
        case .bow: "arrow.down.to.line"
        case .scan: "binoculars"
        case .peek: "eye.circle"
        case .listen: "ear"
        case .ponder: "brain.head.profile"
        case .laugh: "face.smiling.inverse"
        case .yawn: "mouth"
        case .doze: "zzz"
        case .sigh: "wind"
        case .frown: "eyebrow"
        case .scoff: "theatermasks"
        case .doubleTake: "arrow.uturn.backward"
        case .dance: "figure.dance"
        case .sway: "water.waves"
        case .stretch: "figure.flexibility"
        case .cheer: "hands.clap"
        case .shy: "hand.raised"
        case .bounce: "metronome"
        }
    }

    var duration: Double {
        switch self {
        case .nod, .shake: 1.3
        case .wink: 0.85
        case .smile: 2.4
        case .surprise: 1.55
        case .talk: 3
        case .bow: 1.65
        case .scan: 2.8
        case .peek: 1.85
        case .listen: 2.2
        case .ponder: 2.65
        case .laugh: 1.9
        case .yawn: 2.7
        case .doze: 3.2
        case .sigh: 2.3
        case .frown: 1.7
        case .scoff: 1.65
        case .doubleTake: 1.45
        case .dance: 5.2
        case .sway: 4.1
        case .stretch: 3.5
        case .cheer: 2.2
        case .shy: 2.85
        case .bounce: 3.2
        }
    }

    func apply(progress x: Float, to pose: inout [String: Float],
               ranges: [String: ClosedRange<Float>]? = nil) {
        let weight = min(1, max(0, min(x, 1 - x) * 5))
        func set(_ key: String, _ target: Float) {
            let base = pose[key] ?? 0
            let value = base + (target - base) * weight
            if let ranges {
                guard let range = ranges[key] else { return }
                pose[key] = min(range.upperBound, max(range.lowerBound, value))
            } else {
                pose[key] = value
            }
        }
        func eyes(_ left: Float, _ right: Float) {
            set("ParamEyeLOpen", left)
            set("ParamEyeROpen", right)
        }
        func brows(_ left: Float, _ right: Float) {
            set("ParamBrowLForm", left)
            set("ParamBrowRForm", right)
        }
        func body(_ yaw: Float, _ pitch: Float, _ roll: Float) {
            set("ParamBodyAngleX", yaw)
            set("ParamBodyAngleY", pitch)
            set("ParamBodyAngleZ", roll)
        }
        let phase = x * 2 * .pi
        switch self {
        case .dance:
            let swing = sin(phase * 4)
            let beat = -cos(phase * 8)
            body(8 * swing, 5 * beat, -7 * cos(phase * 4))
            set("ParamAngleX", 16 * sin(phase * 4 - 0.5))
            set("ParamAngleZ", 17 * sin(phase * 4 + 0.7))
            set("ParamAngleY", 7 * beat)
            set("ParamMouthForm", 1)
            set("ParamMouthOpenY", 0.3 + 0.23 * swing)
        case .sway:
            body(5 * sin(phase * 2), 0, 9 * sin(phase * 2))
            set("ParamAngleZ", 23 * sin(phase * 2 - 0.6))
            set("ParamEyeBallX", 0.4 * cos(phase * 2))
        case .stretch:
            let lift = pow(sin(.pi * x), 2)
            body(2, 9 * lift, 6 * sin(phase))
            set("ParamAngleY", 25 * lift)
            set("ParamAngleZ", 12 * sin(phase))
            set("ParamBreath", lift)
            eyes(1 - lift, 1 - lift)
        case .cheer:
            let jump = pow(sin(phase * 1.5), 2)
            body(6 * sin(phase), 10 * jump - 4, 6 * sin(phase * 1.5))
            set("ParamAngleY", 19 * jump)
            set("ParamMouthForm", 1)
            set("ParamMouthOpenY", 0.6 + 0.35 * jump)
            brows(0.7, 0.7)
            eyes(0.15, 0.15)
        case .shy:
            body(-7, -6, 6)
            set("ParamAngleX", -19)
            set("ParamAngleY", -12)
            set("ParamAngleZ", 13)
            set("ParamCheek", 1)
            set("ParamEyeBallX", 0.73 * sin(phase))
            set("ParamEyeBallY", -0.5)
            eyes(0.7, 0.7)
        case .bounce:
            let beat = sin(phase * 5)
            body(2 * cos(phase * 2.5), beat * 8, 3 * sin(phase * 2.5))
            set("ParamAngleY", 15 * sin(phase * 5 - 0.45))
            set("ParamAngleX", 9 * cos(phase * 2.5))
            set("ParamBreath", 0.5 + 0.5 * beat)
        case .nod:
            set("ParamAngleY", 3 - 25 * pow(sin(x * 2 * .pi), 2))
        case .shake:
            set("ParamAngleX", 25 * sin(x * 4 * .pi))
        case .wink:
            set("ParamEyeLOpen", 0)
            set("ParamEyeLSmile", 1)
            set("ParamAngleZ", 11)
            set("ParamMouthForm", 1)
        case .smile:
            for side in ["L", "R"] {
                set("ParamEye\(side)Smile", 1)
                set("ParamEye\(side)Open", 0.1)
            }
            set("ParamMouthForm", 1)
            set("ParamMouthOpenY", 0.42)
            set("ParamCheek", 1)
            set("ParamAngleZ", -8)
        case .surprise:
            set("ParamMouthForm", -0.75)
            set("ParamMouthOpenY", 0.9)
            set("ParamBrowLY", 1)
            set("ParamBrowRY", 1)
            set("ParamEyeLOpen", 1)
            set("ParamEyeROpen", 1)
            set("ParamAngleY", 12)
        case .talk:
            set("ParamMouthOpenY", abs(sin(x * 35)) * (0.65 + 0.26 * cos(x * 22)))
            set("ParamMouthForm", 0.35 + 0.6 * sin(x * 21))
        case .bow:
            let dip = eased(x, from: 0.05, to: 0.43) * (1 - eased(x, from: 0.56, to: 0.96))
            set("ParamAngleY", -29 * dip)
            set("ParamAngleZ", -5 * dip)
            eyes(1 - dip, 1 - dip)
        case .scan:
            let turn = eased(x, from: 0.33, to: 0.66)
            set("ParamAngleX", -22 + 45 * turn)
            set("ParamEyeBallX", -0.85 + 1.7 * eased(x, from: 0.29, to: 0.49))
            set("ParamAngleZ", 5 - 10 * turn)
        case .peek:
            let lean = eased(x, from: 0.15, to: 0.42)
            set("ParamEyeBallX", 0.86)
            set("ParamEyeBallY", -0.36)
            set("ParamAngleX", 15 * lean)
            set("ParamAngleZ", -16 * lean)
            eyes(0.82, 0.55)
        case .listen:
            set("ParamAngleX", -12)
            set("ParamAngleY", 7)
            set("ParamAngleZ", 19 + 3 * sin(x * 2 * .pi))
            set("ParamEyeBallX", -0.32)
            brows(0.46, 0.86)
        case .ponder:
            set("ParamAngleY", 4 + 8 * eased(x, from: 0.31, to: 0.62))
            set("ParamAngleZ", -12)
            set("ParamEyeBallY", 0.83)
            set("ParamEyeBallX", -0.52 + 0.82 * eased(x, from: 0.49, to: 0.61))
            eyes(0.62, 0.78)
            brows(0.28, 0.73)
        case .laugh:
            let bounce = pow(sin(x * 4 * .pi), 2)
            set("ParamMouthForm", 1)
            set("ParamMouthOpenY", 0.4 + 0.52 * bounce)
            set("ParamAngleY", 7 + 12 * bounce)
            set("ParamAngleZ", -7 + 4 * sin(x * 2 * .pi))
            eyes(0.12 + 0.15 * bounce, 0.12 + 0.15 * bounce)
        case .yawn:
            let peak = eased(x, from: 0.15, to: 0.47) * (1 - eased(x, from: 0.59, to: 0.86))
            set("ParamMouthOpenY", peak)
            set("ParamMouthForm", -0.5)
            set("ParamAngleY", 17 * peak)
            eyes(1 - peak, 1 - peak)
        case .doze:
            let drift = eased(x, from: 0.08, to: 0.60)
            let jolt = eased(x, from: 0.61, to: 0.73) * (1 - eased(x, from: 0.76, to: 0.92))
            set("ParamAngleY", -21 * drift + 34 * jolt)
            set("ParamAngleZ", 12 * drift * (1 - jolt))
            let lids = 1 - 0.98 * drift * (1 - jolt)
            eyes(lids, lids)
        case .sigh:
            let inhale = eased(x, from: 0.08, to: 0.39)
            let exhale = eased(x, from: 0.40, to: 0.80)
            set("ParamBreath", inhale * (1 - exhale))
            set("ParamAngleY", 10 * inhale - 24 * exhale)
            set("ParamMouthOpenY", 0.5 * sin(exhale * .pi))
            eyes(1 - 0.68 * exhale, 1 - 0.68 * exhale)
        case .frown:
            set("ParamAngleY", -7)
            set("ParamMouthForm", -1)
            set("ParamMouthOpenY", 0)
            brows(-0.88, -0.88)
            eyes(0.41, 0.41)
        case .scoff:
            let twitch = sin(eased(x, from: 0.21, to: 0.65) * .pi)
            set("ParamAngleZ", 12)
            set("ParamAngleX", 15 * twitch)
            set("ParamEyeBallX", -0.7)
            set("ParamMouthForm", 1)
            set("ParamMouthOpenY", 0.27 * twitch)
            brows(0.84, -0.2)
            eyes(0.84, 0.40)
        case .doubleTake:
            let turn = eased(x, from: 0.25, to: 0.47)
            let startle = sin(eased(x, from: 0.32, to: 0.74) * .pi)
            set("ParamAngleX", -10 + 35 * turn)
            set("ParamEyeBallX", -0.65 + 1.58 * eased(x, from: 0.24, to: 0.37))
            set("ParamAngleY", 9 * startle)
            set("ParamMouthOpenY", 0.48 * startle)
            brows(0.8 * startle, 0.8 * startle)
        }
    }
}

private func eased(_ value: Float, from start: Float, to end: Float) -> Float {
    let progress = min(1, max(0, (value - start) / (end - start)))
    return progress * progress * (3 - 2 * progress)
}

struct Performance {
    private static let blinkTimes: [Float] = [2.4, 6.5, 6.77, 11.8, 15.1, 20.2, 24.3]
    private static let idleLooks: [(start: Float, end: Float, direction: SIMD2<Float>)] = [
        (4.1, 5.3, SIMD2(-0.45, 0.18)),
        (9.5, 11.4, SIMD2(0.54, 0.12)),
        (17.1, 18.5, SIMD2(-0.14, -0.46)),
        (22, 23.45, SIMD2(0.38, 0.31))
    ]

    var expression = ""
    var overrides: [String: Float] = [:]
    var gesture: Gesture?
    var motion: String?
    var elapsed: Double = 0
    private var time: Double = 0
    private var gaze = SIMD2<Float>.zero

    mutating func play(_ action: Gesture) {
        motion = nil
        gesture = action
        elapsed = 0
    }

    mutating func play(motion name: String) {
        gesture = nil
        motion = name
        elapsed = 0
    }

    mutating func frame(for avatar: Avatar, delta: Double, idle: Bool, cursor: SIMD2<Float>?,
                        face: [String: Float], physicsStrength: Float = 1) -> [String: Float] {
        time += delta
        elapsed += delta
        var pose = avatar.rig.defaults
        let t = Float(time)
        if idle {
            applyIdle(at: t, freeLook: cursor == nil && face.isEmpty, to: &pose, rig: avatar.rig)
            if let key = avatar.motions.keys.sorted().first(where: { $0.lowercased().hasPrefix("idle ") }),
               let clip = avatar.motions[key], clip.duration > 0 {
                clip.apply(at: time.truncatingRemainder(dividingBy: clip.duration), to: &pose)
            }
        }
        if let cursor, face.isEmpty {
            gaze += (cursor - gaze) * Float(1 - exp(-delta * 9))
            let idleX = (pose["ParamAngleX"] ?? 0) - (avatar.rig.defaults["ParamAngleX"] ?? 0)
            let idleY = (pose["ParamAngleY"] ?? 0) - (avatar.rig.defaults["ParamAngleY"] ?? 0)
            pose["ParamAngleX"] = gaze.x * 23 + idleX * 0.25
            pose["ParamAngleY"] = gaze.y * 19 + idleY * 0.30
            pose["ParamEyeBallX"] = gaze.x
            pose["ParamEyeBallY"] = gaze.y
            pose["ParamBodyAngleX"] = gaze.x * 6
        }
        // Let the shoulders follow a tracked head when the rig exposes body axes.
        for axis in ["X", "Y", "Z"] {
            let key = "ParamBodyAngle" + axis
            if let angle = face["ParamAngle" + axis], let value = pose[key], let range = avatar.rig.ranges[key] {
                pose[key] = min(range.upperBound, max(range.lowerBound, value + angle * 0.19))
            }
        }
        pose.merge(face) { _, value in value }
        if let name = motion, let clip = avatar.motions[name] {
            clip.apply(at: elapsed, to: &pose)
            if elapsed >= clip.duration { motion = nil }
        }
        avatar.expressions[expression]?.apply(to: &pose)
        if let action = gesture {
            if elapsed < action.duration {
                action.apply(progress: Float(elapsed / action.duration), to: &pose, ranges: avatar.rig.ranges)
            } else { gesture = nil }
        }
        pose.merge(overrides) { _, value in value }
        avatar.physics?.apply(delta: delta, parameters: &pose, ranges: avatar.rig.ranges, strength: physicsStrength)
        pose.merge(overrides) { _, value in value }
        return pose
    }

    private func applyIdle(at time: Float, freeLook: Bool, to pose: inout [String: Float], rig: Rig) {
        let phase = time.truncatingRemainder(dividingBy: 26.4)
        var lids: Float = 1
        if let blink = Self.blinkTimes.first(where: { phase >= $0 - 0.066 && phase <= $0 + 0.13 }) {
            lids = 1 - eased(phase, from: blink - 0.066, to: blink)
                * (1 - eased(phase, from: blink + 0.025, to: blink + 0.13))
        }
        var glance = SIMD2<Float>.zero
        if freeLook, let look = Self.idleLooks.first(where: { ($0.start...$0.end).contains(phase) }) {
            let weight = eased(phase, from: look.start, to: look.start + 0.16)
                * (1 - eased(phase, from: look.end - 0.27, to: look.end))
            glance = look.direction * weight
        }

        func offset(_ key: String, _ amount: Float) {
            guard let base = pose[key], let range = rig.ranges[key] else { return }
            pose[key] = min(range.upperBound, max(range.lowerBound, base + amount))
        }
        for key in ["ParamEyeLOpen", "ParamEyeROpen"] {
            if let range = rig.ranges[key], let open = pose[key] {
                pose[key] = range.lowerBound + (open - range.lowerBound) * lids
            }
        }
        if let range = rig.ranges["ParamBreath"] {
            let breath = (1 - cos(time * 1.56 + 0.31 * sin(time * 0.37))) / 2
            pose["ParamBreath"] = range.lowerBound + (range.upperBound - range.lowerBound) * breath
        }
        offset("ParamEyeBallX", glance.x)
        offset("ParamEyeBallY", glance.y)
        offset("ParamAngleX", 2.2 * sin(time * 0.73) + 1.1 * sin(time * 0.31) + 11 * glance.x)
        offset("ParamAngleY", 1.7 * sin(time * 0.97) + 1.1 * sin(time * 0.53) + 9 * glance.y)
        offset("ParamAngleZ", 2.7 * sin(time * 0.49) + 1.3 * sin(time * 1.09) - 8 * glance.x)
        offset("ParamBodyAngleX", 1.4 * sin(time * 0.54) + 2.8 * glance.x)
        offset("ParamBodyAngleZ", 1.1 * sin(time * 0.43) - 1.4 * glance.x)
    }
}
