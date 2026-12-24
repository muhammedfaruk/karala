import AppKit

/// Belge pencereden küçükse ortalar.
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposed)
        guard let d = documentView?.frame else { return r }
        if r.width > d.width { r.origin.x = (d.width - r.width) / 2 }
        if r.height > d.height { r.origin.y = (d.height - r.height) / 2 }
        return r
    }
}

/// Kullanıcı elle yakınlaştırana kadar belgeyi pencereye sığdırır.
final class CanvasScrollView: NSScrollView {
    /// Sığdırırken izin verilen en büyük ölçek.
    var maxFit: CGFloat = 1
    var onZoom: ((CGFloat) -> Void)?
    private var autoFit = true

    init(document: NSView) {
        super.init(frame: .zero)
        contentView = CenteringClipView()
        documentView = document
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = 0.05
        maxMagnification = 8
        backgroundColor = .underPageBackgroundColor
        contentView.backgroundColor = .underPageBackgroundColor
        NotificationCenter.default.addObserver(self, selector: #selector(userMagnified),
                                               name: NSScrollView.didEndLiveMagnifyNotification, object: self)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if autoFit { fit() }
    }

    func fit() {
        autoFit = true
        guard let size = documentView?.frame.size, frame.width > 40, frame.height > 40 else { return }
        setZoom(min(maxFit, (frame.width - 24) / size.width, (frame.height - 24) / size.height))
    }

    func zoom(by factor: CGFloat) {
        autoFit = false
        setZoom(magnification * factor)
    }

    @objc private func userMagnified() { zoom(by: 1) }

    private func setZoom(_ z: CGFloat) {
        magnification = z
        onZoom?(magnification)
    }
}
