import Foundation

enum BuiltIn: String, CaseIterable, Identifiable, Codable {
    case arch, radium, puer
    var id: String { rawValue }

    var name: String {
        switch self {
        case .arch: "Arch-chan"
        case .radium: "Radium Holly"
        case .puer: "Puer in catenis"
        }
    }

    var details: String {
        switch self {
        case .arch: "Волосы и аксессуар"
        case .radium: "Чёлка, руки, ноги и корпус"
        case .puer: "Глаза, голова и корпус"
        }
    }

    private var path: String {
        switch self {
        case .arch: "Arch/arch chan model0.model3.json"
        case .radium: "Radium/atomholly.model3.json"
        case .puer: "Puer/Puerincatenis.model3.json"
        }
    }

    static func resourceRoot(in directory: URL) -> URL? {
        // SwiftPM can expose the copied Resources directory itself or its parent.
        [directory.appendingPathComponent("Resources"), directory].first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent(arch.path).path)
        }
    }

    static let resources: URL = {
        if let root = Bundle.main.resourceURL.flatMap(resourceRoot) { return root }
        let module = Bundle.module
        return module.resourceURL.flatMap(resourceRoot) ?? resourceRoot(in: module.bundleURL) ?? module.bundleURL
    }()
    static let extras = allCases.filter { $0 != .arch }
    private var folder: URL { self == .arch ? Self.resources : ModelPack.folder }
    var manifest: URL { folder.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath() }
    var preview: URL { Self.resources.appendingPathComponent(path).deletingLastPathComponent().appendingPathComponent("Preview.png") }
    var directory: String { String(path.split(separator: "/")[0]) }
    var installed: Bool { available(in: folder) }

    func available(in root: URL) -> Bool {
        let url = root.appendingPathComponent(path)
        guard let data = try? Data(contentsOf: url),
              let files = try? JSONDecoder().decode(Export.self, from: data).FileReferences else { return false }
        let names = [files.Moc] + files.Textures + [files.Physics].compactMap { $0 }
        return names.allSatisfy { (try? Avatar.asset($0, in: url.deletingLastPathComponent())) != nil }
    }
}
