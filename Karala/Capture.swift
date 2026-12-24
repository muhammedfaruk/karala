import AppKit
import Carbon.HIToolbox

enum CaptureMode { case area, screen }

enum Capture {
    /// macOS'in kendi seçim arayüzünü kullanır (Boşluk tuşu pencere seçimine geçer).
    /// Kullanıcı Esc ile vazgeçerse `nil` döner.
    static func run(_ mode: CaptureMode, completion: @escaping (NSImage?) -> Void) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("karala-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        switch mode {
        case .area:
            process.arguments = ["-i", "-x", "-o", url.path]
        case .screen:
            process.arguments = ["-x", "-R", mouseScreenRect(), url.path]
        }
        process.terminationHandler = { _ in
            let image = (try? Data(contentsOf: url)).flatMap(NSImage.init(data:))
            try? FileManager.default.removeItem(at: url)
            DispatchQueue.main.async { completion(image) }
        }
        do { try process.run() } catch { completion(nil) }
    }

    /// Farenin bulunduğu ekran, sol üst kökenli koordinatlarla.
    private static func mouseScreenRect() -> String {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.screens[0]
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID()
        let r = CGDisplayBounds(id)
        return [r.minX, r.minY, r.width, r.height].map { String(Int($0)) }.joined(separator: ",")
    }

    static func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        CGRequestScreenCaptureAccess()
        let alert = NSAlert()
        alert.messageText = "Ekran kaydı izni gerekiyor"
        alert.informativeText = "Sistem Ayarları › Gizlilik ve Güvenlik › Ekran Kaydı bölümünde Karala'yı aç, sonra uygulamayı kapatıp yeniden başlat."
        alert.addButton(withTitle: "Ayarları Aç")
        alert.addButton(withTitle: "Vazgeç")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        return false
    }
}

/// Uygulama arka plandayken de çalışan kısayollar. Erişilebilirlik izni gerektirmez.
enum HotKeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var installed = false

    @discardableResult
    static func register(keyCode: Int, modifiers: Int, action: @escaping () -> Void) -> Bool {
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                DispatchQueue.main.async { HotKeys.actions[id.id]?() }
                return noErr
            }, 1, &spec, nil, nil)
        }
        let id = UInt32(actions.count + 1)
        actions[id] = action
        var ref: EventHotKeyRef?
        return RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x4953_5254, id: id),
                                   GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
