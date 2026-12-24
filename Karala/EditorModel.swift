import AppKit

final class EditorModel: ObservableObject {
    @Published var doc: Document
    @Published var tool: Tool = .arrow { didSet { if tool != oldValue { toolChanged() } } }
    @Published private(set) var color: NSColor
    @Published private(set) var lineWidth: CGFloat
    @Published private(set) var filled = false
    @Published var selection: UUID?
    @Published var pendingCrop: CGRect?
    @Published var zoom: CGFloat = 1
    @Published var notice: String?
    /// Yalnızca videoda dolu.
    let duration: Double?
    @Published var currentTime: Double?
    /// Yeni işaretin videoda görünme süresi (saniye).
    static let defaultLength = 3.0

    /// Mozaik ve kırpma videoda desteklenmiyor.
    var tools: [Tool] { duration == nil ? Tool.allCases : Tool.allCases.filter { $0 != .pixelate && $0 != .crop } }

    @Published private var undoStack: [Document] = []
    @Published private var redoStack: [Document] = []
    private var coalesceKey: String?
    private var savedDoc: Document

    static let palette: [NSColor] = [
        NSColor.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .black, .white,
    ].map { $0.usingColorSpace(.sRGB)! }

    init(doc: Document, videoDuration: Double? = nil) {
        self.doc = doc
        duration = videoDuration
        currentTime = videoDuration == nil ? nil : 0
        savedDoc = doc
        let d = UserDefaults.standard
        if let c = d.array(forKey: "color") as? [Double], c.count == 4 {
            color = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3])
        } else {
            color = Self.palette[0]
        }
        let w = d.double(forKey: "lineWidth")
        lineWidth = w > 0 ? w : 4
    }

    // MARK: Geri alma

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var isDirty: Bool { doc != savedDoc }
    func markSaved(_ d: Document? = nil) { savedDoc = d ?? doc }

    /// Aynı anahtarla art arda gelen değişiklikler (ör. kaydırıcı) tek adım sayılır.
    func perform(coalescing key: String? = nil, _ body: (inout Document) -> Void) {
        let before = doc
        body(&doc)
        guard doc != before else { return }
        if key == nil || key != coalesceKey { push(before) }
        coalesceKey = key
    }

    /// Fareyle sürükleme bitince, başlangıç halini tek adım olarak kaydeder.
    func finishDrag(from before: Document) {
        guard doc != before else { return }
        push(before)
        coalesceKey = nil
    }

    private func push(_ d: Document) {
        undoStack.append(d)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack = []
    }

    func undo() {
        guard let d = undoStack.popLast() else { return }
        redoStack.append(doc)
        restore(d)
    }

    func redo() {
        guard let d = redoStack.popLast() else { return }
        undoStack.append(doc)
        restore(d)
    }

    private func restore(_ d: Document) {
        doc = d
        coalesceKey = nil
        pendingCrop = nil
        if selected == nil { selection = nil }
    }

    // MARK: Seçim ve stil

    var selected: Annotation? { doc.annotations.first { $0.id == selection } }

    func select(_ a: Annotation?) {
        selection = a?.id
        guard let a else { return }
        color = a.color
        lineWidth = a.lineWidth
        if a.kind == .rect || a.kind == .ellipse { filled = a.filled }
    }

    func setColor(_ c: NSColor) {
        guard let c = c.usingColorSpace(.sRGB) else { return }
        color = c
        UserDefaults.standard.set([c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map(Double.init), forKey: "color")
        updateSelected("color") { $0.color = c }
    }

    func setLineWidth(_ w: CGFloat) {
        lineWidth = w
        UserDefaults.standard.set(Double(w), forKey: "lineWidth")
        updateSelected("width") { $0.lineWidth = w }
    }

    func setFilled(_ f: Bool) {
        filled = f
        updateSelected("fill") { if $0.kind == .rect || $0.kind == .ellipse { $0.filled = f } }
    }

    private func updateSelected(_ key: String, _ body: (inout Annotation) -> Void) {
        guard let id = selection else { return }
        perform(coalescing: "\(key)-\(id)") { d in
            if let i = d.annotations.firstIndex(where: { $0.id == id }) { body(&d.annotations[i]) }
        }
    }

    func replace(_ a: Annotation) {
        if let i = doc.annotations.firstIndex(where: { $0.id == a.id }) { doc.annotations[i] = a }
    }

    func deleteSelected() {
        guard let id = selection else { return }
        perform { $0.annotations.removeAll { $0.id == id } }
        selection = nil
    }

    func nudgeSelected(by d: CGSize) {
        guard let a = selected else { return }
        perform(coalescing: "nudge-\(a.id)") { doc in
            if let i = doc.annotations.firstIndex(where: { $0.id == a.id }) { doc.annotations[i] = a.offset(by: d) }
        }
    }

    /// En üstteki işareti bulur; mozaikler en altta aranır.
    func hit(_ p: CGPoint, tolerance: CGFloat) -> Annotation? {
        let hits = doc.annotations.reversed().filter { $0.isVisible(at: currentTime) && $0.contains(p, tolerance: tolerance) }
        return hits.first { $0.kind != .pixelate } ?? hits.first
    }

    var nextNumber: Int { (doc.annotations.filter { $0.kind == .number }.map(\.number).max() ?? 0) + 1 }

    // MARK: Videoda görünme süresi

    var newTimeRange: ClosedRange<Double>? {
        guard let duration, let now = currentTime else { return nil }
        // Sona çok yakınsa işaret göz açıp kapayana kadar kaybolmasın.
        let start = max(0, min(now, duration - 0.5))
        return start...max(start, min(start + Self.defaultLength, duration))
    }

    /// Uçlardan birini taşır; aralık en az `minLength` kalır. Geri alma kaydını çağıran yapar.
    func setRange(of a: Annotation, start: Double? = nil, end: Double? = nil) {
        guard let duration, let r = a.timeRange else { return }
        let shortest = min(VideoTimelineView.minLength, duration)
        var lower = max(start ?? r.lowerBound, 0), upper = min(end ?? r.upperBound, duration)
        if upper - lower < shortest {
            if end == nil { lower = max(upper - shortest, 0); upper = max(upper, lower + shortest) }
            else { upper = min(lower + shortest, duration); lower = min(lower, upper - shortest) }
        }
        var copy = doc.annotations.first { $0.id == a.id } ?? a
        copy.timeRange = lower...upper
        replace(copy)
    }

    // MARK: Kırpma

    func applyCrop() {
        guard let r = pendingCrop, let cropped = doc.cropped(to: r) else { return }
        perform { $0 = cropped }
        pendingCrop = nil
        selection = nil
        tool = .select
    }

    private func toolChanged() {
        pendingCrop = nil
        if tool != .select { selection = nil }
    }
}
