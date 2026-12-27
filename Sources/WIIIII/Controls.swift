import SwiftUI
import UniformTypeIdentifiers

private let blue = Color(red: 0.13, green: 0.34, blue: 0.87)
private let ink = Color(red: 0.1, green: 0.15, blue: 0.25)

private struct Preview: NSViewRepresentable {
    let stage: StageView
    func makeNSView(context: Context) -> StageView { stage }
    func updateNSView(_ view: StageView, context: Context) {}
}

private struct Tile: ButtonStyle {
    var active = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity)
            .foregroundStyle(active ? .white : ink)
            .background(active ? blue : Color(red: 0.945, green: 0.96, blue: 0.985),
                        in: RoundedRectangle(cornerRadius: 11))
            .opacity(configuration.isPressed ? 0.64 : 1)
    }
}

struct Controls: View {
    @ObservedObject var studio: Studio
    @ObservedObject var tracker: FaceTracker
    @StateObject private var downloads = ModelDownloads()
    @State private var dropping = false
    @State private var showGuide = false
    @State private var showModels = false
    @State private var group = Gesture.Group.main
    @State private var showParameters = false

    var body: some View {
        HStack(spacing: 0) {
            stage
            Divider()
            inspector.frame(width: 350).background(.white)
        }
        .background(.white)
        .foregroundStyle(ink)
        .tint(blue)
        .preferredColorScheme(.light)
        .ignoresSafeArea()
        .frame(minWidth: 790, minHeight: 610)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 16).strokeBorder(blue, lineWidth: 3).padding(5)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL else { return false }
            studio.load(url)
            return true
        } isTargeted: { dropping = $0 }
        .sheet(isPresented: $showModels) { ModelGallery(studio: studio, downloads: downloads) }
        .alert("WIIIII", isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })) {
            Button("Закрыть") { studio.error = nil }
        } message: { Text(studio.error ?? "") }
    }

    private var stage: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.89, green: 0.94, blue: 1), .white,
                                    Color(red: 0.83, green: 0.88, blue: 0.99)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { context, size in
                for x in stride(from: 12.0, to: size.width, by: 24) {
                    for y in stride(from: 12.0, to: size.height, by: 24) {
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)),
                                     with: .color(blue.opacity(0.13)))
                    }
                }
            }
            Preview(stage: studio.preview).padding(.top, 24).padding(.bottom, 53)
            VStack {
                HStack {
                    Spacer()
                    HStack(spacing: 7) {
                        Circle().fill(studio.running ? Color(red: 0.05, green: 0.65, blue: 0.45) : .orange)
                            .frame(width: 7, height: 7)
                        Text(studio.running ? (studio.action.isEmpty ? "Запущено" : studio.action) : "Остановлено")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7).background(.white.opacity(0.88), in: Capsule())
                }
                Spacer()
                HStack(spacing: 12) {
                    Button { studio.preferences.zoom = max(0.7, studio.preferences.zoom - 0.1) } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }.help("Уменьшить")
                    Slider(value: $studio.preferences.zoom, in: 0.7...3).frame(width: 112)
                    Button { studio.preferences.zoom = min(3, studio.preferences.zoom + 0.1) } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }.help("Увеличить")
                    Divider().frame(height: 17)
                    Button("\(Int((studio.preferences.zoom * 100).rounded()))%") {
                        studio.preferences.zoom = 1
                    }.font(.system(size: 12, weight: .medium).monospacedDigit()).frame(width: 40).help("Сбросить масштаб")
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18).frame(height: 40)
                .background(.white.opacity(0.95), in: Capsule())
                .shadow(color: ink.opacity(0.09), radius: 8, y: 3)
            }.padding(18)
        }
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "waveform").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(blue.gradient, in: RoundedRectangle(cornerRadius: 9))
                Text("WIIIII").font(.system(size: 17, weight: .heavy, design: .rounded)).tracking(1.3)
                Spacer()
                Button { showGuide.toggle() } label: {
                    Image(systemName: "questionmark.circle").font(.system(size: 17))
                }.buttonStyle(.plain).help("Как добавить свою модель").popover(isPresented: $showGuide) { guide }
            }.padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    model
                    Divider()
                    gestures
                    Divider()
                    physics
                    tracking
                    Divider()
                    desktop
                }.padding(.horizontal, 24).padding(.bottom, 22)
            }
        }
    }

    private var model: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Button { showModels = true } label: {
                        HStack(spacing: 6) {
                            Text(studio.avatar.name).font(.system(size: 23, weight: .bold)).lineLimit(1).truncationMode(.middle)
                            Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain).help("Выбрать персонажа")
                    Text("Live2D   ·   Параметры  \(studio.avatar.rig.ids.count)").foregroundStyle(.secondary).font(.callout)
                }
                Spacer()
                Button(action: studio.choose) {
                    Image(systemName: "folder.badge.plus").font(.system(size: 16)).frame(width: 32, height: 32)
                }.buttonStyle(.plain).help("Открыть модель…  ⌘O")
                Menu {
                    Button("Открыть модель…", action: studio.choose)
                    Button("Перечитать файлы") { studio.load(studio.avatar.url) }
                    Button("Показать в Finder") { NSWorkspace.shared.activateFileViewerSelecting([studio.avatar.url]) }
                    Divider()
                    Button("Вернуть Arch-chan") { studio.load(Avatar.demo) }
                } label: { Image(systemName: "ellipsis.circle").font(.system(size: 16)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            HStack(spacing: 10) {
                Button {
                    if studio.running { studio.stop() } else { studio.start() }
                } label: {
                    Label(studio.running ? "Стоп" : "Запустить", systemImage: studio.running ? "stop.fill" : "play.fill")
                        .font(.system(size: 13, weight: .semibold)).frame(height: 39)
                }.buttonStyle(Tile(active: true))
                Button { studio.showDesktop(!studio.onDesktop) } label: {
                    Label(studio.onDesktop ? "Скрыть" : "На экран", systemImage: "macwindow.on.rectangle")
                        .font(.system(size: 13, weight: .semibold)).frame(height: 39)
                }.buttonStyle(Tile(active: studio.onDesktop)).help("Персонаж без фона поверх окон")
            }
            if !studio.avatar.warnings.isEmpty {
                Text("Пропущены файлы — " + studio.avatar.warnings.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var gestures: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Действия").font(.headline)
                Text("\(Gesture.allCases.count)").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Сбросить", action: studio.reset).buttonStyle(.plain).foregroundStyle(blue).font(.callout)
            }
            Picker("Группа действий", selection: $group) {
                ForEach(Gesture.Group.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(group.actions, id: \.self) { gesture in
                    let active = studio.action == gesture.title
                    Button { studio.play(gesture) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: gesture.symbol).font(.system(size: 17, weight: .medium))
                                .foregroundStyle(active ? .white : blue)
                            Text(gesture.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                        }.frame(height: 58)
                    }.buttonStyle(Tile(active: active)).help("wiiiii \(gesture.rawValue)")
                }
            }
            if !studio.avatar.expressions.isEmpty {
                Picker("Выражение", selection: $studio.expression) {
                    Text("По умолчанию").tag("")
                    ForEach(studio.avatar.expressions.keys.sorted(), id: \.self) { name in
                        Text(name.replacingOccurrences(of: ".exp3.json", with: "")).tag(name)
                    }
                }
            }
            HStack(spacing: 10) {
                Button { showParameters.toggle() } label: {
                    Label("Параметры", systemImage: "slider.horizontal.3")
                }
                .font(.callout).buttonStyle(.plain).foregroundStyle(blue)
                .popover(isPresented: $showParameters, arrowEdge: .leading) { parameters }
                Spacer()
                if !studio.avatar.motions.isEmpty {
                    Menu("Клипы модели") {
                        ForEach(studio.avatar.motions.keys.sorted(), id: \.self) { key in
                            Button(key) { studio.play(motion: key) }
                        }
                    }.fixedSize()
                }
            }
        }
    }

    private var physics: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let physics = studio.avatar.physics, physics.groupCount > 0 {
                HStack(spacing: 10) {
                    Text("Физика").font(.headline)
                    Slider(value: $studio.physicsStrength, in: 0...2)
                        .accessibilityLabel("Сила физики")
                    Button("\(Int((studio.physicsStrength * 100).rounded()))%") {
                        studio.physicsStrength = 1
                    }.buttonStyle(.plain).foregroundStyle(blue).monospacedDigit().frame(width: 43)
                        .help("Вернуть 100%")
                }
                let description = studio.avatar.builtIn?.details ?? "Групп физики — \(physics.groupCount)"
                Text(description + "  ·  0% выключает физику").foregroundStyle(.secondary).font(.caption)
            } else {
                Text("В модели нет настроенной физики").foregroundStyle(.secondary).font(.callout)
            }
        }
    }

    private var tracking: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Движения в покое")
                Spacer()
                Toggle("Движения в покое", isOn: $studio.preferences.idle).labelsHidden()
            }
            HStack {
                Text("Следить за курсором")
                Spacer()
                Toggle("Следить за курсором", isOn: $studio.preferences.follow).labelsHidden()
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Мимика с камеры")
                    if tracker.active || tracker.status != "Камера выключена" {
                        Text(tracker.status).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Toggle("Камера", isOn: Binding(get: { tracker.active }, set: { value in
                    if value { studio.start(); tracker.start() } else { tracker.stop() }
                })).labelsHidden()
            }.help("Локальная обработка лица без записи видео. Для остановки отключите переключатель.")
        }.toggleStyle(.switch).controlSize(.small).font(.body)
    }

    private var desktop: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Частота кадров")
                Spacer()
                Picker("FPS", selection: $studio.preferences.fps) {
                    ForEach([24, 30, 60], id: \.self) { Text("\($0)").tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 136)
            }
            if studio.onDesktop {
                HStack {
                    Text("Высота на экране")
                    Slider(value: $studio.preferences.height, in: 180...840)
                    Text("\(Int(studio.preferences.height))").monospacedDigit()
                }
                Toggle("Пропускать клики", isOn: $studio.preferences.clickThrough)
                    .toggleStyle(.switch).controlSize(.small)
                Text(studio.preferences.clickThrough ? "Отключите пропуск кликов, чтобы переместить персонажа." :
                     "Перетаскивайте персонажа мышью.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var parameters: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Параметры").font(.headline)
                Spacer()
                Button("Сбросить", action: studio.reset)
            }
            Text("Ползунок фиксирует значение до сброса.").foregroundStyle(.secondary).font(.callout)
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(studio.avatar.rig.ids, id: \.self) { id in
                        if let limits = studio.avatar.rig.ranges[id], limits.lowerBound < limits.upperBound {
                            let fixed = studio.performance.overrides[id]
                            let value = fixed ?? studio.pose[id] ?? 0
                            HStack {
                                Text(id).lineLimit(1).frame(width: 145, alignment: .leading).help(id)
                                    .foregroundStyle(fixed != nil ? blue : ink)
                                Slider(value: Binding(get: { value }, set: { try? studio.set([id: $0]) }), in: limits)
                                Text(String(format: "%.2f", value)).monospacedDigit().frame(width: 48, alignment: .trailing)
                            }
                        }
                    }
                }.padding(.trailing, 10)
            }
        }.frame(width: 370, height: 420).padding(20)
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Своя модель Live2D").font(.title2.bold())
            Text("1. Нарисуйте персонажа в PSD. Разнесите по слоям зрачки, веки, рот, волосы и тело. Дорисуйте скрытые края.")
            Text("2. В Cubism Editor назначьте сетки и деформеры, настройте повороты головы, глаза и рот. Сохраните проект .cmo3.")
            Text("3. Экспортируйте MOC3 для приложения. Перетащите папку или .model3.json сюда. Оставьте текстуры и .moc3 рядом в исходной структуре.")
            Text("Программа читает файлы на месте. После правок выберите «Перечитать файлы» в меню модели.")
                .foregroundStyle(.secondary)
            Link("Руководство по экспорту ↗", destination: URL(string: "https://docs.live2d.com/en/cubism-editor-manual/export-moc3-motion3-files/")!)
        }.fixedSize(horizontal: false, vertical: true).frame(width: 318, alignment: .leading).padding(22)
    }
}
