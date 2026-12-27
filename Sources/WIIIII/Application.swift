import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var studio: Studio?
    private var window: NSWindow?
    private var port: CFMessagePort?
    private var pendingURL: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let studio = try Studio()
            self.studio = studio
            let root = Controls(studio: studio, tracker: studio.tracker)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 714),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            self.window = window
            window.isReleasedWhenClosed = false
            window.title = "WIIIII"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.backgroundColor = .white
            window.appearance = NSAppearance(named: .aqua)
            window.delegate = self
            window.contentView = NSHostingView(rootView: root)
            window.contentMinSize = NSSize(width: 790, height: 610)
            window.center()
            window.setFrameAutosaveName("WIIIII.Studio")
            installMenus()
            window.makeKeyAndOrderFront(nil)
            if let pendingURL { studio.load(pendingURL) }
            studio.start()
            port = Commands.listen(studio)
            if port == nil { studio.error = "Канал команд занят. Проверьте, запущена ли ещё одна копия WIIIII." }
            NSApp.activate(ignoringOtherApps: true)
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }

    private func installMenus() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let menu = NSMenu(title: title)
            item.submenu = menu
            bar.addItem(item)
            return menu
        }
        let app = menu("WIIIII")
        app.addItem(withTitle: "О WIIIII", action: #selector(NSApp.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Скрыть WIIIII", action: #selector(NSApp.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Завершить WIIIII", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        let file = menu("Модель")
        file.addItem(withTitle: "Открыть…", action: #selector(choose), keyEquivalent: "o").target = self
        file.addItem(withTitle: "Перечитать файлы", action: #selector(reload), keyEquivalent: "r").target = self
        file.addItem(withTitle: "На экран / скрыть", action: #selector(toggleDesktop), keyEquivalent: "d").target = self
        let windows = menu("Окно")
        windows.addItem(withTitle: "Свернуть", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "Закрыть", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }

    @objc private func choose() { studio?.choose() }
    @objc private func reload() { if let studio { studio.load(studio.avatar.url) } }
    @objc private func toggleDesktop() { if let studio { studio.showDesktop(!studio.onDesktop) } }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, url.isFileURL else { return }
        if let studio { studio.load(url) } else { pendingURL = url }
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        if let port { CFMessagePortInvalidate(port) }
        studio?.stop()
    }
}

@main
enum Application {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == "--control" {
            let args = Array(CommandLine.arguments.dropFirst(2))
            if args.isEmpty || args == ["--help"] { print(Commands.usage); exit(0) }
            do {
                let data = try Commands.send(args)
                FileHandle.standardOutput.write(data + Data([10]))
                let result = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                exit(result?["ok"] as? Bool == true ? 0 : 1)
            } catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
        } else {
            let application = NSApplication.shared
            let delegate = AppDelegate()
            application.setActivationPolicy(.regular)
            application.delegate = delegate
            withExtendedLifetime(delegate) { application.run() }
        }
    }
}
