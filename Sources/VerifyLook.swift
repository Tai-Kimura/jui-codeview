import AppKit

// docs/verify/11 5f: the board's look. The parts are rounded (12) with the edge in the kind's colour and a soft
// shadow; each column has a lane on the ground; the right panel floats on a rounded plate with a shadow to its left.
// Everything is drawn in the canvas as before (no layer of its own for the ground or the lanes); the plate and its
// shadow are the only views added (a layer colour and a shadow path, no backing store of their own).

/// the board canvas draws its boxes in the board's shape (the legend and the panel keep the plain boxes)
var vBoxRounded = false

func vIsDark() -> Bool { NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

/// 11 5h.3: the layer the parts unrelated to the selection are drawn in (the labels' contrast measured, CHECK F)
func vFaintAlpha() -> CGFloat { vIsDark() ? 0.30 : 0.40 }
/// 11 5h.2: the layer of the faint lines (the weak ones' colour and width)
let vFaintLineAlpha: CGFloat = 0.18
/// 11 5g.8: the weak lines' layer
let vWeakLineAlpha: CGFloat = 0.55

/// 11 5h.2-5h.3: begins one transparent layer at `alpha` over `rect` and notes it in what is drawn (scenarios):
/// a layer not begun is a layer not noted, so the tests see it go. End it with ctx.endTransparencyLayer(); ctx.restoreGState().
func vBeginFaintLayer(_ ctx: CGContext, _ alpha: CGFloat, _ rect: NSRect, _ vp: VerifyPage?, lines: Bool) {
    ctx.saveGState(); ctx.setAlpha(alpha); ctx.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
    guard vTrace, let vp, vp.drawn != nil, alpha < vWeakLineAlpha || !lines else { return }
    if lines { vp.drawn!.lineAlpha = alpha } else { vp.drawn!.partAlpha = alpha }
}

/// the columns' lanes, in the canvas's view coordinates
func vDrawLanes(_ cv: SpecCanvas, _ dirty: NSRect) {
    guard let v = cv.v, let vp = v.verify, vp.isBoard, vp.colX.count > 1 else { return }
    let spacing = vp.colX[1] - vp.colX[0]
    let pad = max(0, min(10, (spacing - vp.colW - 12) / 2))
    let a: CGFloat = vIsDark() ? 0.05 : 0.09
    for (i, x) in vp.colX.enumerated() {
        // 5f.5: x, width and radius at the figure's scale; the top stays 6 above the figure at every zoom (scaled, it
        // would go under the caption's and the zoom buttons' plates), the height is the figure's at its scale + 6
        // (zf is not used: it maps only the rects that start inside the figure, and the lane starts above it)
        let z = vp.zoom
        let r = NSRect(x: (x - pad) * z, y: vp.figY - 6, width: (vp.colW + 2 * pad) * z, height: vp.figH * z + 6)
        let s = r.offsetBy(dx: -v.offsetX, dy: -v.offsetY)
        guard s.intersects(dirty) else { continue }
        VTint(column: i).band.withAlphaComponent(a).setFill()
        NSBezierPath(roundedRect: s, xRadius: 16 * vp.zoom, yRadius: 16 * vp.zoom).fill()
    }
}

/// the panel's plate: the panel's ground as a layer colour, rounded on the board
final class SoftPlate: NSView {
    var radius: CGFloat = 14 { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Pal.chrome.cgColor
            layer?.borderColor = Pal.chromeLine.cgColor
        }
        layer?.borderWidth = radius > 0 ? 0.5 : 0
        layer?.cornerRadius = radius; layer?.masksToBounds = true
    }
}

/// the shadow under the floating panel (falls to the left; blur 16, black 25 %)
final class SlabShadow: NSView {
    var radius: CGFloat = 14
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        guard let l = layer else { return }
        l.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        l.shadowColor = NSColor.black.cgColor; l.shadowOpacity = 0.25; l.shadowRadius = 16
        l.shadowOffset = CGSize(width: -6, height: 0)
    }
}

extension SpecHost {
    /// from layout(): the panel's plate (floating, 8 pt in from the right, top and bottom on the board; flush on a
    /// part's page) and the ground around it
    func layoutPlate(mainW: CGFloat, sw: CGFloat) {
        let board = v?.verify?.isBoard == true
        plate.isHidden = partSide.isHidden
        plateShadow.isHidden = plate.isHidden || !board
        plate.frame = board ? NSRect(x: mainW + 8, y: 8, width: max(0, sw - 16), height: max(0, bounds.height - 16))
                            : NSRect(x: mainW, y: 0, width: sw, height: bounds.height)
        plate.radius = board ? 14 : 0
        plateShadow.frame = plate.frame
        partSide.frame = plate.bounds
        if board { wantsLayer = true; effectiveAppearance.performAsCurrentDrawingAppearance { self.layer?.backgroundColor = Pal.bg.cgColor } }
        else { layer?.backgroundColor = nil }
    }
}
