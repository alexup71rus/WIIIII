import Foundation
import CryptoKit
import Combine

struct ModelPack: Decodable {
    let source: String
    let url: URL?
    let bytes: Int?
    let sha256: String?

    static let catalog: [String: ModelPack] = {
        guard let data = try? Data(contentsOf: BuiltIn.resources.appendingPathComponent("Models.json")),
              let entries = try? JSONDecoder().decode([String: ModelPack].self, from: data) else { return [:] }
        return entries
    }()

    static var folder: URL {
        if Bundle.main.bundleIdentifier != "local.aleksandr.WIIIII",
           let root = ProcessInfo.processInfo.environment["WIIIII_MODELS_DIR"], !root.isEmpty {
            return URL(fileURLWithPath: root, isDirectory: true)
        }
        return URL.applicationSupportDirectory.appending(path: "WIIIII/Models/v1", directoryHint: .isDirectory)
    }

    func download(_ item: BuiltIn) async throws {
        guard let url else { throw AvatarError("Нет адреса модели.") }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (file, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw AvatarError("Не удалось скачать модель с GitHub. Повторите попытку позже.")
        }
        try install(item, file, into: Self.folder)
    }

    func install(_ item: BuiltIn, _ archive: URL, into root: URL) throws {
        guard item != .arch, let bytes, let sha256,
              try archive.resourceValues(forKeys: [.fileSizeKey]).fileSize == bytes,
              SHA256.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe))
                .map({ String(format: "%02x", $0) }).joined() == sha256 else {
            throw AvatarError("Архив повреждён. Повторите загрузку.")
        }
        let fs = FileManager.default
        let stage = root.appendingPathComponent(UUID().uuidString)
        try fs.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: stage) }
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", archive.path, stage.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0, item.available(in: stage) else {
            throw AvatarError("Не удалось распаковать модель. Проверьте свободное место.")
        }
        let directory = item.directory
        let extracted = stage.appendingPathComponent(directory)
        let destination = root.appendingPathComponent(directory)
        if fs.fileExists(atPath: destination.path) {
            _ = try fs.replaceItemAt(destination, withItemAt: extracted, backupItemName: "previous-" + UUID().uuidString,
                                     options: [.withoutDeletingBackupItem])
        } else {
            try fs.moveItem(at: extracted, to: destination)
        }
    }
}

@MainActor
final class ModelDownloads: ObservableObject {
    @Published private(set) var busy: Set<BuiltIn> = []
    @Published private(set) var errors: [BuiltIn: String] = [:]

    func start(_ item: BuiltIn) {
        guard !item.installed, busy.insert(item).inserted else { return }
        errors[item] = nil
        Task {
            defer { busy.remove(item) }
            do {
                guard let pack = ModelPack.catalog[item.id] else { throw AvatarError("Нет данных модели.") }
                try await pack.download(item)
            } catch {
                errors[item] = error.localizedDescription
            }
        }
    }
}
