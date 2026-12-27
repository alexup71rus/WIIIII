import SwiftUI

struct ModelGallery: View {
    @ObservedObject var studio: Studio
    @ObservedObject var downloads: ModelDownloads
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Модели").font(.title.bold())
                Spacer()
                Button("Открыть файл…") {
                    dismiss()
                    DispatchQueue.main.async { studio.choose() }
                }.buttonStyle(.borderedProminent)
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
                    .help("Закрыть")
            }
            HStack(spacing: 12) {
                ForEach(BuiltIn.allCases) { item in card(item) }
            }
            ForEach(BuiltIn.extras) { item in
                if let error = downloads.errors[item] {
                    Text(item.name + " — " + error).font(.callout).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let recent = studio.preferences.recent, !recent.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Мои модели").font(.headline)
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(recent, id: \.self) { path in
                                let url = URL(fileURLWithPath: path)
                                HStack {
                                    Button { select(url) } label: {
                                        HStack {
                                            Image(systemName: studio.avatar.url.path == path ? "checkmark.circle.fill" : "person.crop.square")
                                                .foregroundStyle(Color.accentColor)
                                            Text(String(url.lastPathComponent.dropLast(".model3.json".count))).bold()
                                            Text(url.deletingLastPathComponent().path).foregroundStyle(.secondary)
                                                .truncationMode(.middle)
                                            Spacer()
                                        }.contentShape(Rectangle()).lineLimit(1)
                                    }.buttonStyle(.plain).help(path)
                                    Button { studio.forget(path) } label: { Image(systemName: "minus.circle") }
                                        .buttonStyle(.plain).help("Убрать из списка, сохранив файлы на диске")
                                }.frame(height: 25).padding(.trailing, 12)
                            }
                        }
                    }.frame(height: CGFloat(min(3, recent.count)) * 33)
                }
            }
            Divider()
            Text("Свою модель можно открыть из файла .model3.json. Оставьте текстуры и .moc3 рядом с ним в исходных папках.")
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
        }.padding(24).frame(width: 638).background(Color.white)
    }

    private func select(_ url: URL) {
        dismiss()
        if url != studio.avatar.url { studio.load(url) }
    }

    private func card(_ item: BuiltIn) -> some View {
        let active = item == studio.avatar.builtIn
        let color: Color = switch item {
        case .arch: Color(red: 0.87, green: 0.92, blue: 1)
        case .radium: Color(red: 1, green: 0.94, blue: 0.74)
        case .puer: Color(red: 0.94, green: 0.87, blue: 0.96)
        }
        let installed = item.installed
        let pack = ModelPack.catalog[item.id]
        let busy = downloads.busy.contains(item)
        return ZStack(alignment: .top) {
            Button { select(item.manifest) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .topTrailing) {
                        LinearGradient(colors: [color.opacity(0.52), color], startPoint: .top, endPoint: .bottom)
                        if let image = NSImage(contentsOf: item.preview) {
                            Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity)
                                .saturation(installed ? 1 : 0.35).opacity(installed ? 1 : 0.5)
                        }
                        if active {
                            Image(systemName: "checkmark.circle.fill").font(.title2)
                                .foregroundStyle(.white, Color.accentColor).padding(10)
                        }
                    }.frame(height: 190)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name).font(.system(size: 15, weight: .semibold))
                        Text(item.details).font(.caption).foregroundStyle(.secondary)
                    }.padding(12)
                }
                .background(.white).clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14).strokeBorder(active ? Color.accentColor : .black.opacity(0.10),
                                                                   lineWidth: active ? 2 : 1)
                }
            }.buttonStyle(.plain).disabled(!installed).accessibilityLabel(item.name).help(pack?.source ?? item.name)
            if !installed {
                Button { downloads.start(item) } label: {
                    HStack(spacing: 6) {
                        if busy { ProgressView().controlSize(.small).tint(.white) }
                        else { Image(systemName: "arrow.down.circle") }
                        Text(busy ? "Загрузка…" : "Скачать · \(Int((Double(pack?.bytes ?? 0) / 1e6).rounded())) МБ")
                            .font(.system(size: 12, weight: .semibold))
                    }.foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color.accentColor, in: Capsule())
                }
                .buttonStyle(.plain).disabled(busy).padding(.top, 143)
                .accessibilityLabel("Скачать " + item.name)
                .help((pack?.source ?? "") + "\nЗагрузка с GitHub Releases\n" + (pack?.url?.absoluteString ?? ""))
            }
        }
    }
}
