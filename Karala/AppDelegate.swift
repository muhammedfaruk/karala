import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var editors: [EditorWindowController] = []
    private var welcome: NSWindow?
    private var statusItem: NSStatusItem?
    private var capturing = false
    private let recording = RecordingController()
    private var videos: [VideoEditorController] = []
    /// Kayıt süresince gizlenen kendi pencerelerimiz.
    private var hiddenWindows: [NSWindow] = []
    private var quitAfterRecording = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMenu()
        buildStatusItem()
        HotKeys.register(keyCode: kVK_ANSI_4, modifiers: controlKey | shiftKey) { [weak self] in self?.capture(.area) }
        // Sistem Ayarları'nda macOS'in kendi ⌘⇧4 kısayolu kapalıysa devreye girer.
        HotKeys.register(keyCode: kVK_ANSI_4, modifiers: cmdKey | shiftKey) { [weak self] in self?.capture(.area) }
        HotKeys.register(keyCode: kVK_ANSI_3, modifiers: controlKey | shiftKey) { [weak self] in self?.capture(.screen) }
        HotKeys.register(keyCode: kVK_ANSI_5, modifiers: controlKey | shiftKey) { [weak self] in self?.toggleRecording(nil) }
        recording.onChange = { [weak self] in self?.updateStatusItem() }
        recording.onFinish = { [weak self] in self?.recordingFinished($0) }
        showWelcome(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows && editors.isEmpty && recording.state == .idle { showWelcome(nil) }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Dosya yarım kalmasın: önce kaydı bitir.
        if recording.state == .recording || recording.state == .stopping {
            quitAfterRecording = true
            Task { await recording.stop() }
            return .terminateCancel
        }
        editors.forEach { $0.canvas.commitText() }
        videos.forEach { $0.canvas.commitText() }
        let dirty = editors.filter { $0.model.isDirty }.count + videos.filter { $0.model.isDirty }.count
        guard dirty > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Kaydedilmemiş \(dirty) resim veya video var"
        alert.informativeText = "Şimdi çıkarsan yaptığın işaretlemeler kaybolur."
        alert.addButton(withTitle: "Vazgeç")
        alert.addButton(withTitle: "Kaydetmeden Çık").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    // MARK: Yakalama

    @objc func captureArea(_ sender: Any?) { capture(.area) }
    @objc func captureScreen(_ sender: Any?) { capture(.screen) }

    private func capture(_ mode: CaptureMode) {
        guard !capturing, recording.state != .selecting, Capture.ensurePermission() else { return }
        capturing = true
        // Kendi pencerelerimiz görüntüye girmesin.
        let wasActive = NSApp.isActive
        if wasActive { NSApp.hide(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasActive ? 0.35 : 0.05)) { [weak self] in
            Capture.run(mode) { image in
                guard let self else { return }
                self.capturing = false
                if let image {
                    let f = DateFormatter()
                    f.dateFormat = "yyyy-MM-dd HH.mm.ss"
                    self.openEditor(image, title: "Ekran Resmi " + f.string(from: Date()))
                } else if wasActive {
                    NSApp.unhide(nil)
                }
            }
        }
    }

    private func openEditor(_ image: NSImage, title: String) {
        guard let doc = Document(nsImage: image) else { return }
        welcome?.orderOut(nil)
        let editor = EditorWindowController(doc: doc, title: title)
        editor.onClose = { [weak self] e in self?.editors.removeAll { $0 === e } }
        editors.append(editor)
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        editor.showWindow(nil)
        editor.window?.makeKeyAndOrderFront(nil)
        editor.window?.orderFrontRegardless()
    }

    // MARK: Video

    @objc func toggleRecording(_ sender: Any?) {
        if recording.state == .recording {
            Task { await recording.stop() }
            return
        }
        guard recording.state == .idle, !capturing, Capture.ensurePermission() else { return }
        hiddenWindows = (editors.compactMap(\.window) + videos.compactMap(\.window) + [welcome].compactMap { $0 })
            .filter(\.isVisible)
        hiddenWindows.forEach { $0.orderOut(nil) }
        recording.selectRegion()
    }

    private func recordingFinished(_ url: URL?) {
        let hidden = hiddenWindows
        hiddenWindows = []
        if quitAfterRecording {
            quitAfterRecording = false
            hidden.forEach { $0.orderFront(nil) }
            // Kaydedilmemiş resim varsa çıkış uyarısı yine görünür.
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return
        }
        hidden.filter { url == nil || $0 !== welcome }.forEach { $0.orderFront(nil) }
        guard let url else { return }
        openVideo(url)
    }

    private func openVideo(_ url: URL) {
        Task { [self] in
            do {
                let video = try await VideoEditorController.open(url)
                video.onClose = { [weak self] v in self?.videos.removeAll { $0 === v } }
                videos.append(video)
                welcome?.orderOut(nil)
                NSApp.activate(ignoringOtherApps: true)
                video.window?.makeKeyAndOrderFront(nil)
            } catch {
                message("Video açılamadı", url.lastPathComponent + "\n" + error.localizedDescription)
            }
        }
    }

    @objc private func toggleAudio(_ sender: Any?) { RecordingController.recordsAudio.toggle() }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let active = recording.state == .recording
        button.image = NSImage(systemSymbolName: active ? "record.circle.fill" : "pencil.tip.crop.circle",
                               accessibilityDescription: active ? "Karala, kayıt sürüyor" : "Karala")
        button.contentTintColor = active ? .systemRed : nil
        button.imagePosition = .imageLeading
        button.title = active ? " " + recording.elapsedText : ""
    }

    // MARK: Dosya ve pano

    @objc func openImage(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .movie]
        panel.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true {
                openVideo(url)
            } else if let image = NSImage(contentsOf: url) {
                openEditor(image, title: url.deletingPathExtension().lastPathComponent + " (işaretli)")
            } else {
                message("Resim açılamadı", url.lastPathComponent)
            }
        }
    }

    /// Metin düzenlenirken ⌘V metin alanına gider; diğer durumda panodaki resmi açar.
    @objc func paste(_ sender: Any?) {
        guard let image = NSImage(pasteboard: .general) else {
            return message("Panoda resim yok", "Önce bir resim kopyala, sonra yeniden dene.")
        }
        openEditor(image, title: "Panodan")
    }

    private func message(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    // MARK: Pencere ve menüler

    @objc private func toggleLoginItem(_ sender: Any?) {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            message("Ayar değiştirilemedi", error.localizedDescription)
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleLoginItem):
            item.state = SMAppService.mainApp.status == .enabled ? .on : .off
        case #selector(toggleRecording):
            item.title = recording.state == .recording ? "Kaydı Durdur" : "Video Kaydet"
            return recording.state == .idle || recording.state == .recording
        case #selector(toggleAudio):
            item.state = RecordingController.recordsAudio ? .on : .off
            return recording.state == .idle
        default:
            break
        }
        return true
    }

    @objc func showWelcome(_ sender: Any?) {
        if welcome == nil {
            let view = WelcomeView(
                area: { [weak self] in self?.capture(.area) }, screen: { [weak self] in self?.capture(.screen) },
                video: { [weak self] in self?.toggleRecording(nil) },
                open: { [weak self] in self?.openImage(nil) }, paste: { [weak self] in self?.paste(nil) })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Karala"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            welcome = window
        }
        NSApp.activate(ignoringOtherApps: true)
        welcome?.makeKeyAndOrderFront(nil)
    }

    private func item(_ title: String, _ action: Selector, _ key: String = "",
                      _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        i.target = target
        return i
    }

    private func captureItems() -> [NSMenuItem] {
        [item("Alan veya Pencere Yakala", #selector(captureArea), "4", [.control, .shift], target: self),
         item("Tüm Ekranı Yakala", #selector(captureScreen), "3", [.control, .shift], target: self),
         item("Video Kaydet", #selector(toggleRecording), "5", [.control, .shift], target: self),
         item("Videoda Bilgisayar Sesini Kaydet", #selector(toggleAudio), target: self)]
    }

    private func buildStatusItem() {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "pencil.tip.crop.circle", accessibilityDescription: "Karala")
        let menu = NSMenu()
        captureItems().forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(item("Resim veya Video Aç…", #selector(openImage), target: self))
        menu.addItem(item("Panodaki Resmi Aç", #selector(paste), target: self))
        menu.addItem(.separator())
        menu.addItem(item("Oturum Açılınca Başlat", #selector(toggleLoginItem), target: self))
        menu.addItem(.separator())
        menu.addItem(item("Çık", #selector(NSApplication.terminate), target: NSApp))
        status.menu = menu
        statusItem = status
    }

    private func buildMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            main.addItem(holder)
        }
        typealias E = EditorWindowController
        add("Karala", [
            item("Karala Hakkında", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Karala'yı Gizle", #selector(NSApplication.hide), "h"),
            .separator(),
            item("Çık", #selector(NSApplication.terminate), "q"),
        ])
        add("Dosya", captureItems() + [
            .separator(),
            item("Resim veya Video Aç…", #selector(openImage), "o"),
            item("Kaydet…", #selector(E.saveImage), "s"),
            .separator(),
            item("Pencereyi Kapat", #selector(NSWindow.performClose), "w"),
        ])
        add("Düzen", [
            item("Geri Al", #selector(E.undoEdit), "z"),
            item("Yinele", #selector(E.redoEdit), "z", [.command, .shift]),
            .separator(),
            item("Kes", #selector(NSText.cut), "x"),
            item("Kopyala", #selector(NSText.copy(_:)), "c"),
            item("Yapıştır", #selector(NSText.paste), "v"),
            item("Tümünü Seç", #selector(NSText.selectAll), "a"),
        ])
        add("Görüntü", [
            item("Yakınlaştır", #selector(E.zoomInImage), "+"),
            item("Uzaklaştır", #selector(E.zoomOutImage), "-"),
            item("Pencereye Sığdır", #selector(E.zoomToFit), "0"),
        ])
        add("Pencere", [
            item("Küçült", #selector(NSWindow.performMiniaturize), "m"),
            item("Başlangıç Penceresi", #selector(showWelcome), "1", target: self),
        ])
        return main
    }
}
