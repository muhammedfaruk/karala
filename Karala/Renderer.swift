import AppKit

/// Düzenlenen resim ve üzerindeki işaretler.
struct Document: Equatable {
    var image: CGImage
    /// Nokta başına piksel (Retina ekranda 2).
    var scale: CGFloat
    var annotations: [Annotation] = []
    var pixelSize: CGSize

    var size: CGSize { CGSize(width: pixelSize.width / scale, height: pixelSize.height / scale) }
    var rect: CGRect { CGRect(origin: .zero, size: size) }

    init(image: CGImage, scale: CGFloat) {
        self.image = image
        self.scale = scale
        pixelSize = CGSize(width: image.width, height: image.height)
    }

    /// Video için: arka planı saydam, yalnızca işaretleri taşıyan belge.
    init(videoSize: CGSize, scale: CGFloat) {
        let clear = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        image = clear.makeImage()!
        self.scale = scale
        pixelSize = videoSize
    }

    init?(nsImage: NSImage) {
        let rep = nsImage.representations.compactMap { $0 as? NSBitmapImageRep }.max { $0.pixelsWide < $1.pixelsWide }
        guard let cg = rep?.cgImage ?? nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let width = rep?.size.width ?? nsImage.size.width
        self.init(image: cg, scale: width > 0 ? max(CGFloat(cg.width) / width, 0.1) : 1)
    }

    /// Alanı piksel sınırlarına oturtup kırpar, işaretleri yeni konuma kaydırır.
    func cropped(to r: CGRect) -> Document? {
        let px = r.intersection(rect).applying(.init(scaleX: scale, y: scale)).integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard px.width >= 1, px.height >= 1, let cg = image.cropping(to: px) else { return nil }
        var copy = self
        copy.image = cg
        copy.pixelSize = px.size
        copy.annotations = annotations.map { $0.offset(by: CGSize(width: -px.minX / scale, height: -px.minY / scale)) }
        return copy
    }
}

enum Renderer {
    /// Sol üst kökenli (flipped) geçerli NSGraphicsContext içine çizer.
    static func draw(_ doc: Document, extra: Annotation? = nil, hiding hidden: UUID? = nil, at time: Double? = nil, in ctx: CGContext) {
        ctx.saveGState()
        ctx.interpolationQuality = .high
        drawImage(doc.image, in: doc.rect, ctx)
        ctx.clip(to: doc.rect)
        let all = (doc.annotations + (extra.map { [$0] } ?? [])).filter { $0.id != hidden && $0.isVisible(at: time) }
        // Mozaik kaynak resmi örtüyor; diğer işaretlerin altında kalmalı.
        for a in all where a.kind == .pixelate { pixelate(a, doc, ctx) }
        for a in all where a.kind != .pixelate { draw(a, ctx) }
        ctx.restoreGState()
    }

    static func draw(_ a: Annotation, _ ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setStrokeColor(a.color.cgColor)
        ctx.setFillColor(a.color.cgColor)
        ctx.setLineWidth(a.strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch a.kind {
        case .arrow:
            ctx.addPath(a.arrowPath)
            ctx.fillPath()
        case .rect, .ellipse:
            ctx.addPath(a.path)
            a.filled ? ctx.drawPath(using: .fillStroke) : ctx.strokePath()
        case .line, .pen:
            ctx.addPath(a.path)
            ctx.strokePath()
        case .highlighter:
            ctx.setAlpha(0.4)
            ctx.addPath(a.path)
            ctx.strokePath()
        case .text:
            a.attributedText.draw(at: a.start)
        case .number:
            ctx.fillEllipse(in: a.bounds)
            let s = NSAttributedString(string: "\(a.number)", attributes: [
                .font: NSFont.systemFont(ofSize: a.badgeRadius * 1.15, weight: .bold),
                .foregroundColor: a.color.contrasting,
            ])
            let size = s.size()
            s.draw(at: CGPoint(x: a.start.x - size.width / 2, y: a.start.y - size.height / 2))
        case .pixelate, .select, .crop:
            break
        }
    }

    private static func pixelate(_ a: Annotation, _ doc: Document, _ ctx: CGContext) {
        let full = CGRect(x: 0, y: 0, width: doc.image.width, height: doc.image.height)
        let px = a.box.applying(.init(scaleX: doc.scale, y: doc.scale)).integral.intersection(full)
        guard px.width >= 1, px.height >= 1, let part = doc.image.cropping(to: px) else { return }
        let block = max(10, a.lineWidth * 3) * doc.scale
        let w = max(1, Int(px.width / block)), h = max(1, Int(px.height / block))
        guard let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .high
        small.draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let tiny = small.makeImage() else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)
        drawImage(tiny, in: px.applying(.init(scaleX: 1 / doc.scale, y: 1 / doc.scale)), ctx)
        ctx.restoreGState()
    }

    private static func drawImage(_ image: CGImage, in r: CGRect, _ ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: r.size))
        ctx.restoreGState()
    }

    /// Özgün piksel çözünürlüğünde sonuç üretir.
    static func export(_ doc: Document) -> NSBitmapImageRep? {
        let w = Int(doc.pixelSize.width), h = Int(doc.pixelSize.height)
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        let own = doc.image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        func make(_ space: CGColorSpace) -> CGContext? {
            CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        guard let ctx = make(own ?? sRGB) ?? make(sRGB) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: doc.scale, y: -doc.scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        draw(doc, in: ctx)
        NSGraphicsContext.restoreGraphicsState()
        guard let out = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: out)
        rep.size = doc.size
        return rep
    }
}
