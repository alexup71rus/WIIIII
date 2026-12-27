import Foundation
import PurismCore

struct AvatarError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Export: Decodable {
    struct Files: Decodable {
        struct Item: Decodable { let Name: String?; let File: String }
        let Moc: String
        let Textures: [String]
        let Expressions: [Item]?
        let Motions: [String: [Item]]?
        let Physics: String?
    }
    let Version: Int
    let FileReferences: Files
}

// Keep both aligned blocks alive for as long as Purism borrows their memory.
private final class Block {
    let address: UnsafeMutableRawPointer
    init(_ count: Int, alignment: Int) {
        address = .allocate(byteCount: count, alignment: alignment)
    }
    deinit { address.deallocate() }
}

final class Rig {
    private let mocBlock: Block
    private let modelBlock: Block
    let model: OpaquePointer
    let ids: [String]
    let defaults: [String: Float]
    let ranges: [String: ClosedRange<Float>]

    init(data: Data) throws {
        guard (64...128*1024*1024).contains(data.count) else { throw AvatarError("Неверный размер MOC3.") }
        let size = UInt32(data.count)
        let mocMemory = Block(data.count, alignment: Int(csmAlignofMoc))
        data.copyBytes(to: mocMemory.address.assumingMemoryBound(to: UInt8.self), count: data.count)
        guard csmHasMocConsistency(mocMemory.address, size) != 0,
              let moc = csmReviveMocInPlace(mocMemory.address, size) else {
            throw AvatarError("Не удалось прочитать MOC3. Проверьте версию и целостность файла.")
        }
        let bytes = csmGetSizeofModel(moc)
        guard bytes > 0, bytes <= 256 * 1024 * 1024 else { throw AvatarError("Недопустимый размер модели.") }
        let memory = Block(Int(bytes), alignment: Int(csmAlignofModel))
        guard let handle = csmInitializeModelInPlace(moc, memory.address, bytes),
              csmGetDrawableCount(handle) > 0 else { throw AvatarError("В модели нет доступных слоёв.") }
        mocBlock = mocMemory
        modelBlock = memory
        model = handle
        var names: [String] = [], baseline: [String: Float] = [:], limits: [String: ClosedRange<Float>] = [:]
        for i in 0..<Int(csmGetParameterCount(handle)) {
            guard let raw = csmGetParameterIds(handle)[i], let name = String(validatingUTF8: raw) else {
                throw AvatarError("Не удалось прочитать имя параметра.")
            }
            let low = csmGetParameterMinimumValues(handle)[i], high = csmGetParameterMaximumValues(handle)[i]
            let value = csmGetParameterDefaultValues(handle)[i]
            guard low.isFinite, high.isFinite, low <= high, value.isFinite else {
                throw AvatarError("У параметра \(name) неверные границы.")
            }
            names.append(name)
            limits[name] = low...high
            baseline[name] = value
        }
        ids = names
        defaults = baseline
        ranges = limits
        update(baseline)
    }

    func update(_ parameters: [String: Float]) {
        let values = csmGetParameterValues(model)
        for (i, id) in ids.enumerated() {
            let value = parameters[id] ?? defaults[id]!
            let range = ranges[id]!
            values?[i] = value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : defaults[id]!
        }
        csmResetDrawableDynamicFlags(model)
        csmUpdateModel(model)
    }
}

final class Avatar {
    static var demo: URL { BuiltIn.arch.manifest }
    let builtIn: BuiltIn?
    var key: String { builtIn?.id ?? url.path }
    let url: URL
    let name: String
    let rig: Rig
    let textures: [URL]
    let expressions: [String: ExpressionClip]
    let motions: [String: MotionClip]
    let physics: PuppetPhysics?
    let warnings: [String]

    static func manifest(at selected: URL) throws -> URL {
        let url = selected.standardizedFileURL.resolvingSymlinksInPath()
        if try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            let items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.lowercased().hasSuffix(".model3.json") }
            guard items.count == 1 else { throw AvatarError("Выберите конкретный файл .model3.json в папке экспорта.") }
            return try asset(items[0].lastPathComponent, in: url)
        }
        guard url.lastPathComponent.lowercased().hasSuffix(".model3.json") else {
            throw AvatarError("Выберите .model3.json. PSD и .cmo3 сначала нужно экспортировать из Cubism Editor.")
        }
        return url
    }

    static func asset(_ path: String, in directory: URL) throws -> URL {
        let base = directory.standardizedFileURL.resolvingSymlinksInPath()
        let url = base.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("://"), !path.contains("\0"),
              url.path.hasPrefix(base.path + "/") else {
            throw AvatarError("Ссылка выходит за пределы папки модели — \(path)")
        }
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw AvatarError("В папке модели нет файла \(path). Сохраните структуру экспорта.")
        }
        return url
    }

    init(_ selected: URL) throws {
        let manifest = try Self.manifest(at: selected)
        let directory = manifest.deletingLastPathComponent()
        let data = try Data(contentsOf: manifest)
        guard let spec = try? JSONDecoder().decode(Export.self, from: data), spec.Version == 3 else {
            throw AvatarError("Ожидается описание Live2D версии 3 с FileReferences, Moc и Textures.")
        }
        let files = spec.FileReferences
        guard !files.Textures.isEmpty else { throw AvatarError("В описании модели нет текстур.") }
        let rig = try Rig(data: Data(contentsOf: Self.asset(files.Moc, in: directory), options: .mappedIfSafe))
        textures = try files.Textures.map { try Self.asset($0, in: directory) }
        var issues = [String]()
        func optional<T>(_ file: String, decode: (Data) throws -> T) -> T? {
            do { return try decode(Data(contentsOf: Self.asset(file, in: directory))) }
            catch { issues.append(file); return nil }
        }
        physics = files.Physics.flatMap { file in
            optional(file) { try PuppetPhysics(data: $0, defaults: rig.defaults) }
        }
        var expressions = [String: ExpressionClip](), motions = [String: MotionClip]()
        for item in files.Expressions ?? [] {
            let name = item.Name ?? item.File
            expressions[name] = optional(item.File, decode: ExpressionClip.init(data:))
        }
        for (group, items) in files.Motions ?? [:] {
            for (index, item) in items.enumerated() {
                let key = group.isEmpty ? item.File : "\(group) \(index + 1)"
                motions[key] = optional(item.File, decode: MotionClip.init(data:))
            }
        }
        self.rig = rig
        self.expressions = expressions
        self.motions = motions
        warnings = issues
        url = manifest
        builtIn = BuiltIn.allCases.first { $0.manifest == manifest }
        name = builtIn?.name ?? String(manifest.lastPathComponent.dropLast(".model3.json".count))
    }
}
