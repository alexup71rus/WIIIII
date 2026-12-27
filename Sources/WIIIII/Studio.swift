import SwiftUI
import MetalKit

struct Preferences: Codable {
    var modelPath: String?
    var builtIn: BuiltIn?
    var recent: [String]?
    var physicsByModel: [String: Float]?

    var selectedURL: URL {
        if let modelPath { return URL(fileURLWithPath: modelPath) }
        return (builtIn ?? .arch).manifest
    }

    mutating func select(_ avatar: Avatar) {
        builtIn = avatar.builtIn
        modelPath = avatar.builtIn == nil ? avatar.url.path : nil
        if let modelPath {
            recent = [modelPath] + (recent ?? []).filter { $0 != modelPath }
        }
    }

    var zoom: Float = 1
    var idle = true
    var follow = true
    var fps = 30
    var height: Double = 440
    var clickThrough = false

    static func read(from store: UserDefaults) -> Self {
        guard let data = store.data(forKey: "studio"),
              var prefs = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        prefs.zoom = min(3, max(0.7, prefs.zoom))
        prefs.height = min(840, max(180, prefs.height))
        if ![24, 30, 60].contains(prefs.fps) { prefs.fps = 30 }
        if let path = prefs.modelPath, prefs.recent?.contains(path) != true {
            prefs.recent = [path] + (prefs.recent ?? [])
        }
        return prefs
    }
}

@MainActor
final class Studio: ObservableObject {
    @Published private(set) var scene: Scene
    @Published private(set) var running = false
    @Published private(set) var onDesktop = false
    @Published private(set) var action = ""
    @Published var error: String?
    @Published var preferences: Preferences {
        didSet {
            store.set(try? JSONEncoder().encode(preferences), forKey: "studio")
            if preferences.fps != oldValue.fps, running { startTimer() }
            if preferences.height != oldValue.height { sizePanel() }
            panel.ignoresMouseEvents = preferences.clickThrough
            preview.zoom = preferences.zoom
            if !running { preview.draw() }
        }
    }

    let tracker = FaceTracker()
    let preview: StageView
    private let floating: StageView
    private let panel: NSPanel
    private let store: UserDefaults
    private var timer: Timer?
    private var previousTime = 0.0
    private(set) var performance = Performance()
    private(set) var pose: [String: Float] = [:]
    var avatar: Avatar { scene.avatar }
    var physicsStrength: Float {
        get { min(2, max(0, preferences.physicsByModel?[avatar.key] ?? 1)) }
        set {
            var values = preferences.physicsByModel ?? [:]
            values[avatar.key] = min(2, max(0, newValue))
            preferences.physicsByModel = values
            if physicsStrength == 0 { avatar.physics?.reset() }
        }
    }

    func forget(_ path: String) {
        if avatar.url.path == path { load(Avatar.demo) }
        preferences.recent?.removeAll { $0 == path }
        preferences.physicsByModel?[path] = nil
    }

    var expression: String {
        get { performance.expression }
        set {
            objectWillChange.send()
            performance.expression = newValue
            if !running { update(delta: 0) }
        }
    }

    init(store: UserDefaults = .standard) throws {
        self.store = store
        let settings = Preferences.read(from: store)
        preferences = settings
        let painter = try Painter()
        preview = StageView(painter)
        floating = StageView(painter)
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 440),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        var failure: String?
        do {
            scene = try Scene(Avatar(settings.selectedURL), painter: painter)
        } catch {
            guard settings.selectedURL != Avatar.demo else { throw error }
            failure = "Открыта демомодель. \(error.localizedDescription)"
            scene = try Scene(Avatar(Avatar.demo), painter: painter)
        }
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = floating
        panel.ignoresMouseEvents = settings.clickThrough
        sizePanel(initial: true)
        preview.zoom = settings.zoom
        bindScene()
        error = failure
    }

    private func sizePanel(initial: Bool = false) {
        guard let screen = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let h = min(preferences.height, screen.height)
        let w = min(screen.width, h * min(1.6, scene.aspect + 0.14))
        let x = initial ? screen.maxX - w : panel.frame.midX - w / 2
        let y = initial ? screen.minY : panel.frame.minY
        panel.setFrame(NSRect(x: min(max(screen.minX, x), screen.maxX - w),
                              y: min(max(screen.minY, y), screen.maxY - h), width: w, height: h), display: true)
    }

    private func bindScene() {
        preview.scene = scene
        floating.scene = scene
        sizePanel()
        pose = avatar.rig.defaults
        preview.draw()
        if onDesktop { floating.draw() }
    }

    func load(_ selected: URL) {
        do {
            let next = try Scene(Avatar(selected), painter: scene.painter)
            performance = Performance()
            action = ""
            scene = next
            preferences.select(next.avatar)
            bindScene()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func choose() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = true
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.allowedContentTypes = [.json, .folder]
        picker.prompt = "Открыть"
        picker.message = "Выберите файл .model3.json или папку с одной моделью Live2D."
        if picker.runModal() == .OK, let url = picker.url { load(url) }
    }

    func showDesktop(_ visible: Bool) {
        if visible {
            start()
            panel.orderFrontRegardless()
            floating.draw()
        } else { panel.orderOut(nil) }
        onDesktop = visible
    }

    func start() {
        guard !running else { return }
        running = true
        startTimer()
        update(delta: 0)
    }

    private func startTimer() {
        timer?.invalidate()
        previousTime = ProcessInfo.processInfo.systemUptime
        let next = Timer(timeInterval: 1 / Double(preferences.fps), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.running else { return }
                let now = ProcessInfo.processInfo.systemUptime
                self.update(delta: min(0.1, now - self.previousTime))
                self.previousTime = now
            }
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        running = false
        tracker.stop()
        showDesktop(false)
        reset()
    }

    func reset() {
        objectWillChange.send()
        performance = Performance()
        avatar.physics?.reset()
        action = ""
        pose = avatar.rig.defaults
        avatar.rig.update(pose)
        preview.draw()
        if onDesktop { floating.draw() }
    }

    func play(_ gesture: Gesture) {
        start()
        performance.play(gesture)
        action = gesture.title
    }

    func play(motion name: String) {
        start()
        performance.play(motion: name)
        action = name
    }

    func set(_ values: [String: Float]) throws {
        for (key, value) in values {
            guard let limits = avatar.rig.ranges[key], limits.contains(value) else {
                throw AvatarError("Неизвестный параметр или значение вне диапазона — \(key)")
            }
        }
        start()
        performance.overrides.merge(values) { _, new in new }
        objectWillChange.send()
        update(delta: 0)
    }

    private func pointer() -> SIMD2<Float>? {
        let view = onDesktop ? floating : preview
        guard preferences.follow, let window = view.window else { return nil }
        let p = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let radius = max(80, view.bounds.height * 0.45)
        let x = (p.x - view.bounds.midX) / radius
        let y = (p.y - view.bounds.midY) / radius * (view.isFlipped ? -1 : 1)
        return SIMD2(Float(min(1, max(-1, x))), Float(min(1, max(-1, y))))
    }

    private func update(delta: Double) {
        pose = performance.frame(for: avatar, delta: delta, idle: preferences.idle && running,
                                 cursor: running ? pointer() : nil, face: tracker.parameters,
                                 physicsStrength: physicsStrength)
        if performance.gesture == nil, performance.motion == nil, !action.isEmpty { action = "" }
        avatar.rig.update(pose)
        if preview.window?.occlusionState.contains(.visible) == true || !running { preview.draw() }
        if onDesktop { floating.draw() }
    }
}
