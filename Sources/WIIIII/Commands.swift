import Foundation

// Local per-login-session IPC. Commands can only select catalog models and cannot turn on the camera.
enum Commands {
    static let name = ((Bundle.main.bundleIdentifier ?? "local.aleksandr.WIIIII") + ".control") as CFString
    static let usage = """
    wiiiii status | list | start | stop | reset
    wiiiii model arch|radium|puer
    wiiiii physics 0..200
    wiiiii <gesture>    (wiiiii list)
    wiiiii wink | dance | laugh | talk
    wiiiii overlay on|off
    wiiiii expression <name>|off
    wiiiii motion <name>
    wiiiii params '{"ParamAngleX":15,"ParamMouthOpenY":0.5}'
    """

    static func send(_ args: [String]) throws -> Data {
        guard let port = CFMessagePortCreateRemote(nil, name) else {
            throw AvatarError("Сначала запустите WIIIII.app.")
        }
        let data = try JSONEncoder().encode(args)
        var reply: Unmanaged<CFData>?
        let code = CFMessagePortSendRequest(port, 1, data as CFData, 2, 3,
                                            CFRunLoopMode.defaultMode.rawValue, &reply)
        guard code == kCFMessagePortSuccess, let response = reply?.takeRetainedValue() else {
            throw AvatarError("Приложение не ответило на команду.")
        }
        return response as Data
    }

    @MainActor static func listen(_ studio: Studio) -> CFMessagePort? {
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(studio).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let port = CFMessagePortCreateLocal(nil, name, { _, _, data, context in
            guard let context, let data else { return nil }
            let studio = Unmanaged<Studio>.fromOpaque(context).takeUnretainedValue()
            let response = MainActor.assumeIsolated {
                Commands.handle(data as Data, studio: studio)
            }
            return Unmanaged.passRetained(response as CFData)
        }, &context, nil)
        guard let port, let source = CFMessagePortCreateRunLoopSource(nil, port, 0) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return port
    }

    @MainActor static func handle(_ data: Data, studio: Studio) -> Data {
        do {
            guard data.count <= 65536 else { throw AvatarError("Слишком большая команда.") }
            let args = try JSONDecoder().decode([String].self, from: data)
            let avatar = studio.avatar
            var result: [String: Any] = ["ok": true]
            switch (args.first ?? "", args.count) {
            case ("status", 1):
                result["model"] = avatar.name
                result["physics"] = Int((studio.physicsStrength * 100).rounded())
                result["physicsGroups"] = avatar.physics?.groupCount ?? 0
                result["running"] = studio.running
                result["overlay"] = studio.onDesktop
                result["camera"] = studio.tracker.active
                result["action"] = studio.action
                result["expression"] = studio.expression
                result["fps"] = studio.preferences.fps
                result["zoom"] = studio.preferences.zoom
                if !studio.tracker.active { result["values"] = studio.pose }
            case ("list", 1):
                result["models"] = BuiltIn.allCases.map { ["id": $0.id, "name": $0.name, "installed": $0.installed] as [String: Any] }
                result["gestures"] = Gesture.allCases.map(\.rawValue)
                result["expressions"] = avatar.expressions.keys.sorted()
                result["motions"] = avatar.motions.keys.sorted()
                result["parameters"] = avatar.rig.ranges.mapValues { [$0.lowerBound, $0.upperBound] }
            case ("model", 2):
                guard let item = BuiltIn(rawValue: args[1]) else { throw AvatarError("Доступны arch, radium и puer.") }
                guard item.installed else { throw AvatarError("Скачайте персонажа в галерее WIIIII.") }
                if studio.avatar.builtIn != item {
                    studio.load(item.manifest)
                    if let message = studio.error { throw AvatarError(message) }
                }
                result["model"] = studio.avatar.name
            case ("physics", 2):
                guard let value = Int(args[1]), (0...200).contains(value) else {
                    throw AvatarError("Укажите силу физики от 0 до 200 процентов.")
                }
                guard let physics = avatar.physics, physics.groupCount > 0 else {
                    throw AvatarError("У модели нет физики.")
                }
                studio.physicsStrength = Float(value) / 100
                result["physics"] = value
            case ("start", 1): studio.start()
            case ("stop", 1): studio.stop()
            case ("reset", 1): studio.reset()
            case ("overlay", 2) where ["on", "off"].contains(args[1]): studio.showDesktop(args[1] == "on")
            case ("expression", 2):
                guard args[1] == "off" || avatar.expressions[args[1]] != nil else {
                    throw AvatarError("Выражение не найдено. Проверьте list.")
                }
                studio.expression = args[1] == "off" ? "" : args[1]
            case ("motion", 2):
                guard avatar.motions[args[1]] != nil else { throw AvatarError("Движение не найдено. Проверьте list.") }
                studio.play(motion: args[1])
            case ("params", 2):
                let values = try JSONDecoder().decode([String: Float].self, from: Data(args[1].utf8))
                try studio.set(values)
            case let (key, 1):
                guard let gesture = Gesture(rawValue: key) else { throw AvatarError(usage) }
                studio.play(gesture)
            default: throw AvatarError(usage)
            }
            return try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
        } catch {
            return (try? JSONSerialization.data(withJSONObject: ["ok": false, "error": error.localizedDescription])) ?? Data()
        }
    }
}
