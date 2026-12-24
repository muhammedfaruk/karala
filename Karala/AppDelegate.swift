import AppKit
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var editors: [EditorWindowController] = []
    private var welcome: NSWindow?
    private var statusItem: NSStatusItem?
    private var capturing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMenu()
        buildStatusItem()
        HotKeys.register(keyCode: kVK_ANSI_4, modifiers: controlKey | shiftKey) { [weak self] in self?.capture(.area) }
        HotKeys.register(keyCode: kVK_ANSI_3, modifiers: controlKey | shiftKey) { [weak self] in self?.capture(.screen) }
        showWelcome(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows && editors.isEmpty { showWelcome(nil) }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        editors.forEach { $0.canvas.commitText() }
        let dirty = editors.filter { $0.model.isDirty }
        guard !dirty.isEmpty else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Kaydedilmemiş \(dirty.count) resim var"
        alert.informativeText = "Şimdi çıkarsan yaptığın işaretlemeler kaybolur."
        alert.addButton(withTitle: "Vazgeç")
        alert.addButton(withTitle: "Kaydetmeden Çık").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    // MARK: Yakalama

    @objc func captureArea(_ sender: Any?) { capture(.area) }
    @objc func captureScreen(_ sender: Any?) { capture(.screen) }

    private func capture(_ mode: CaptureMode) {
        guard !capturing, Capture.ensurePermission() else { return }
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

    // MARK: Dosya ve pano

    @objc func openImage(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let image = NSImage(contentsOf: url) {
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

    @objc func showWelcome(_ sender: Any?) {
        if welcome == nil {
            let view = WelcomeView(
                area: { [weak self] in self?.capture(.area) }, screen: { [weak self] in self?.capture(.screen) },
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
         item("Tüm Ekranı Yakala", #selector(captureScreen), "3", [.control, .shift], target: self)]
    }

    private func buildStatusItem() {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "pencil.tip.crop.circle", accessibilityDescription: "Karala")
        let menu = NSMenu()
        captureItems().forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(item("Resim Aç…", #selector(openImage), target: self))
        menu.addItem(item("Panodaki Resmi Aç", #selector(paste), target: self))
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
            item("Resim Aç…", #selector(openImage), "o"),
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
