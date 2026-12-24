import SwiftUI

struct ToolbarView: View {
    @ObservedObject var model: EditorModel
    var undo: () -> Void
    var redo: () -> Void
    var copy: () -> Void
    var save: () -> Void
    var fit: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(model.tools) { tool in
                    IconButton(symbol: tool.symbol, help: "\(tool.title) (\(tool.key.uppercased()))",
                               active: model.tool == tool) { model.tool = tool }
                }
                Spacer(minLength: 12)
                IconButton(symbol: "arrow.uturn.backward", help: "Geri al (⌘Z)", action: undo)
                    .disabled(!model.canUndo)
                IconButton(symbol: "arrow.uturn.forward", help: "Yinele (⇧⌘Z)", action: redo)
                    .disabled(!model.canRedo)
                Button("Kopyala", systemImage: "doc.on.doc", action: copy)
                    .help("Panoya kopyala (⌘C)").padding(.leading, 8)
                Button("Kaydet", systemImage: "square.and.arrow.down", action: save)
                    .help("Dosyaya kaydet (⌘S)")
                    .buttonStyle(.borderedProminent)
            }
            HStack(spacing: 7) {
                ForEach(EditorModel.palette, id: \.self) { c in
                    Button { model.setColor(c) } label: {
                        Circle().fill(Color(nsColor: c))
                            .overlay(Circle().strokeBorder(.primary.opacity(0.25)))
                            .frame(width: 18, height: 18)
                            .padding(3)
                            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: model.color == c ? 2 : 0))
                    }
                    .buttonStyle(.plain)
                }
                ColorPicker("Özel renk", selection: Binding(
                    get: { Color(nsColor: model.color) }, set: { model.setColor(NSColor($0)) }
                )).labelsHidden().help("Özel renk")

                Divider().frame(height: 18).padding(.horizontal, 4)
                Image(systemName: "lineweight").foregroundStyle(.secondary)
                Slider(value: Binding(get: { model.lineWidth }, set: { model.setLineWidth($0) }), in: 1...24)
                    .frame(width: 120)
                    .help("Kalınlık / yazı boyutu")
                    .accessibilityLabel("Kalınlık")
                Toggle("İçi dolu", isOn: Binding(get: { model.filled }, set: { model.setFilled($0) }))
                    .toggleStyle(.checkbox)

                Spacer(minLength: 12)
                if model.pendingCrop != nil {
                    Button("Vazgeç") { model.pendingCrop = nil }
                    Button("Kırpmayı uygula") { model.applyCrop() }.buttonStyle(.borderedProminent)
                } else if let notice = model.notice {
                    Label(notice, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
                Button("%\(Int((model.zoom * 100).rounded()))", action: fit)
                    .monospacedDigit().help("Pencereye sığdır (⌘0)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 32, height: 28)
                .foregroundStyle(active ? Color.white : Color.primary)
                .background(active ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct WelcomeView: View {
    var area: () -> Void
    var screen: () -> Void
    var video: () -> Void
    var open: () -> Void
    var paste: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            Text("Ekranı yakala, üzerine işaretle").font(.title2.bold())
            VStack(spacing: 10) {
                Button(action: area) { row("Alan veya pencere seç", "crop", "⌃⇧4") }
                    .buttonStyle(.borderedProminent)
                Button(action: screen) { row("Tüm ekranı yakala", "display", "⌃⇧3") }
                Button(action: video) { row("Video kaydet", "record.circle", "⌃⇧5") }
                Button(action: open) { row("Resim veya video aç", "photo", "⌘O") }
                Button(action: paste) { row("Panodaki resmi aç", "doc.on.clipboard", "⌘V") }
            }
            .controlSize(.large)
            Text("⌃⇧4, ⌃⇧3 ve ⌃⇧5 kısayolları başka uygulamalardayken de çalışır.")
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
        .frame(width: 380)
    }

    private func row(_ title: String, _ symbol: String, _ key: String) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Text(key).opacity(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}
