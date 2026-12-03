import SwiftUI

/// Draws jewel cases into a `GraphicsContext`. Each face is drawn flat in model units under
/// that face's affine transform; lighting is painted, not computed.
enum CaseRenderer {
    private typealias Jewel = ShelfPalette.Jewel

    // MARK: Disc label (web `labelTexture`, a 512 px square)

    static let labelSide: CGFloat = 512

    /// The disc print in label pixels: the recording's cover with a slim title strip, or for
    /// songs without one the brand artwork (indigo field, coral waves, white title label).
    static func drawLabel(_ context: GraphicsContext, title: String?, cover: Image? = nil) {
        let side = labelSide
        let square = CGRect(x: 0, y: 0, width: side, height: side)
        if let cover {
            let image = context.resolve(cover)
            let fill = side / max(1, min(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            context.fill(Path(square), with: .color(ShelfPalette.Jewel.tray))
            context.draw(image, in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        } else {
            context.fill(Path(square), with: .color(ShelfPalette.Disc.field))
            var waves = Path()
            var y: CGFloat = 28
            while y < side {
                waves.move(to: CGPoint(x: -6, y: y - 4))
                waves.addCurve(to: CGPoint(x: side + 6, y: y + 2),
                               control1: CGPoint(x: 175, y: y + 120), control2: CGPoint(x: 325, y: y - 130))
                y += 26
            }
            context.stroke(waves, with: .color(ShelfPalette.Disc.stripe), lineWidth: 5)
        }
        guard let title, !title.isEmpty else { return }
        let text = context.resolve(Text(verbatim: title)
            .font(.custom(Typography.bodyFamily, fixedSize: 28).weight(.bold))
            .foregroundStyle(ShelfPalette.Disc.title))
        // Keep even the lower corners of a two-line label inside the printed circle.
        let maxWidth: CGFloat = 344
        let lineHeight = context.resolve(Text("Ag")
            .font(.custom(Typography.bodyFamily, fixedSize: 28).weight(.bold)))
            .measure(in: CGSize(width: maxWidth, height: .infinity)).height
        let size = text.measure(in: CGSize(width: maxWidth, height: .infinity))
        let width = min(maxWidth, ceil(size.width))
        let height = min(ceil(2 * lineHeight), ceil(size.height))
        let bounds = CGRect(x: (side - width) / 2, y: 361 - height / 2, width: width, height: height)
        let paper = bounds.insetBy(dx: -15, dy: -6)
        context.fill(Path(roundedRect: paper, cornerRadius: 7), with: .color(ShelfPalette.Disc.label))
        context.draw(text, in: bounds)
    }

    // MARK: Case

    static func draw(_ pose: CasePose, title: String, cover: Image?, in context: GraphicsContext) {
        let frame = pose.frame
        let lid = pose.lid
        let point = 1 / frame.unit
        let half = CGSize(width: CaseSpec.width / 2, height: CaseSpec.height / 2)
        let body = CGRect(x: -half.width, y: -half.height, width: CaseSpec.width, height: CaseSpec.height)

        castShadow(frame, in: context)

        // Edges that face the viewer: the spine side and the underside.
        let sideX: CGFloat = frame.depthX >= 0 ? half.width : -half.width
        var side = context
        side.concatenate(frame.side(x: sideX))
        let depth = CGRect(x: CaseSpec.zBack, y: -half.height, width: CaseSpec.zFront - CaseSpec.zBack, height: CaseSpec.height)
        side.fill(Path(depth), with: .linearGradient(
            Gradient(colors: [Jewel.side, Jewel.sideLit, Jewel.side]),
            startPoint: CGPoint(x: depth.minX, y: 0), endPoint: CGPoint(x: depth.maxX, y: 0)))
        if frame.depthX >= 0 {
            let insert = CaseSpec.spineInsert
            side.fill(Path(insert), with: .linearGradient(
                Gradient(colors: [Jewel.paper.opacity(0.62), Jewel.paper.opacity(0.9)]),
                startPoint: CGPoint(x: insert.minX, y: 0), endPoint: CGPoint(x: insert.maxX, y: 0)))
            side.fill(Path(CGRect(x: insert.minX, y: insert.minY, width: insert.width, height: 0.024)), with: .color(Jewel.paperInk))
            spineTitle(title, insert: insert, pointsWide: abs(frame.ez.dx) * insert.width, in: side)
        }
        side.fill(Path(CGRect(x: CaseSpec.zBaseRimBack, y: -half.height, width: CaseSpec.zBaseRimFront - CaseSpec.zBaseRimBack, height: CaseSpec.height)),
                  with: .color(Jewel.edgeShade.opacity(0.75)))

        let capY: CGFloat = frame.depthY >= 0 ? half.height : -half.height
        var cap = context
        cap.concatenate(frame.cap(y: capY))
        cap.fill(Path(CGRect(x: -half.width, y: CaseSpec.zBack, width: CaseSpec.width, height: CaseSpec.zFront - CaseSpec.zBack)),
                 with: .color(Jewel.side))
        cap.fill(Path(CGRect(x: -half.width, y: CaseSpec.zBaseRimBack, width: CaseSpec.width, height: CaseSpec.zBaseRimFront - CaseSpec.zBaseRimBack)),
                 with: .color(Jewel.edgeShade.opacity(0.55)))

        // Back shell and its rim.
        var base = context
        base.concatenate(frame.plane(z: CaseSpec.zBaseRimFront))
        base.fill(Path(body), with: .color(Jewel.well))
        base.fill(ring(body, thickness: CaseSpec.rim), with: metal(body), style: FillStyle(eoFill: true))

        // Tray with the disc well pressed into it.
        var tray = context
        tray.concatenate(frame.plane(z: CaseSpec.zTray))
        let trayRect = CGRect(x: -CaseSpec.traySize.width / 2, y: -CaseSpec.traySize.height / 2,
                              width: CaseSpec.traySize.width, height: CaseSpec.traySize.height)
        tray.fill(Path(trayRect), with: .linearGradient(
            Gradient(colors: [Jewel.trayLit, Jewel.tray]),
            startPoint: CGPoint(x: trayRect.minX, y: trayRect.minY), endPoint: CGPoint(x: trayRect.maxX, y: trayRect.maxY)))
        let well = circle(CaseSpec.discCenter, CaseSpec.discRadius + 0.03)
        tray.fill(well, with: .color(Jewel.well))
        tray.stroke(well, with: .linearGradient(
            Gradient(colors: [Jewel.shadow.opacity(0.7), Jewel.trayLit]),
            startPoint: CGPoint(x: -0.8, y: -0.9), endPoint: CGPoint(x: 0.9, y: 0.9)), lineWidth: 0.014)

        // Hinge-side lacquer strip and its moulded ridges.
        var strip = context
        strip.concatenate(frame.plane(z: CaseSpec.zLacquer))
        let lacquer = CaseSpec.lacquer
        strip.fill(Path(lacquer), with: .linearGradient(
            Gradient(colors: [Jewel.lacquer, Jewel.lacquerLit, Jewel.lacquer]),
            startPoint: CGPoint(x: lacquer.minX, y: 0), endPoint: CGPoint(x: lacquer.maxX, y: 0)))
        var ridges = Path()
        for index in 0..<8 {
            ridges.addRect(CGRect(x: -1.029 + CGFloat(index) * 0.016, y: -0.905, width: 0.006, height: 1.81))
        }
        var ridge = context
        ridge.concatenate(frame.plane(z: CaseSpec.zRidge))
        ridge.fill(ridges, with: .color(Jewel.tray))

        disc(frame, title: title, cover: cover, pose: pose, in: context)
        lidFace(lid, pose: pose, point: point, in: context)

        // One silhouette for the selection glow and the depth falloff.
        var outline = Path(CaseSpec.lidRim).applying(lid.plane(z: CaseSpec.lidZRimFront))
        if pose.glow > 0.01 {
            context.stroke(outline, with: .color(Jewel.glint.opacity(0.85 * pose.glow)), lineWidth: 2)
        }
        let shade = pose.dim + 0.1 * pose.pressed
        if shade > 0.004 {
            outline.addPath(Path(depth).applying(frame.side(x: sideX)))
            outline.addPath(Path(CGRect(x: -half.width, y: CaseSpec.zBack, width: CaseSpec.width, height: CaseSpec.zFront - CaseSpec.zBack))
                .applying(frame.cap(y: capY)))
            context.fill(outline, with: .color(Jewel.shadow.opacity(shade)))
        }
    }

    /// A soft shadow thrown to the right, onto whichever case stands behind this one.
    private static func castShadow(_ frame: CaseFrame, in context: GraphicsContext) {
        var shadow = context
        shadow.concatenate(frame.plane(z: CaseSpec.zBack))
        let x = CaseSpec.width / 2 - 0.02
        let reach: CGFloat = 0.62
        let top = -CaseSpec.height / 2 + 0.34
        let colors = Gradient(colors: [Jewel.shadow.opacity(0.62), Jewel.shadow.opacity(0.28), Jewel.shadow.opacity(0)])
        shadow.fill(Path(CGRect(x: x, y: top, width: reach, height: CaseSpec.height / 2 - top + 0.1)),
                    with: .linearGradient(colors, startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + reach, y: 0)))
        shadow.fill(Path(CGRect(x: x, y: top - reach, width: reach, height: reach)),
                    with: .radialGradient(colors, center: CGPoint(x: x, y: top), startRadius: 0, endRadius: reach))
    }

    private static func spineTitle(_ title: String, insert: CGRect, pointsWide: CGFloat, in side: GraphicsContext) {
        guard pointsWide >= 5 else { return }
        var text = side
        // Reads top to bottom with the cap line toward the back of the case, as the web insert does.
        text.concatenate(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: insert.midX, ty: insert.minY + 0.05))
        let scale = insert.height / 768
        text.scaleBy(x: scale, y: scale)
        text.clip(to: Path(CGRect(x: 0, y: -32, width: 718, height: 64)))
        text.draw(Text(title.uppercased())
            .font(.custom(Typography.bodyFamily, fixedSize: 30).weight(.bold))
            .foregroundStyle(Jewel.paperInk.opacity(0.9)), at: .zero, anchor: .leading)
    }

    private static func disc(_ frame: CaseFrame, title: String, cover: Image?, pose: CasePose, in context: GraphicsContext) {
        let center = CaseSpec.discCenter
        var onTray = context
        onTray.concatenate(frame.plane(z: CaseSpec.zTray))
        onTray.fill(circle(CGPoint(x: center.x + 0.022, y: center.y + 0.03), CaseSpec.discRadius),
                    with: .color(Jewel.shadow.opacity(0.55)))

        var disc = context
        disc.concatenate(frame.plane(z: CaseSpec.zDisc))
        disc.fill(circle(center, CaseSpec.discRadius), with: .linearGradient(
            Gradient(colors: [Jewel.glint.opacity(0.95), Jewel.edge, Jewel.edgeShade]),
            startPoint: CGPoint(x: center.x - 0.7, y: -0.7), endPoint: CGPoint(x: center.x + 0.7, y: 0.7)))

        var art = disc
        var annulus = circle(center, CaseSpec.artRadius)
        annulus.addPath(circle(center, CaseSpec.printInner))
        art.clip(to: annulus, style: FillStyle(eoFill: true))
        var label = art
        let scale = 2 * CaseSpec.artRadius / labelSide
        label.translateBy(x: center.x - CaseSpec.artRadius, y: center.y - CaseSpec.artRadius)
        label.scaleBy(x: scale, y: scale)
        drawLabel(label, title: title, cover: cover)

        // A lacquered print still catches the room: two faint wedges that turn with the light.
        var gleam = art
        gleam.blendMode = .plusLighter
        let turn = Angle(radians: -0.9 + pose.sheen * 0.55)
        let clear = Jewel.glint.opacity(0)
        let bright = Jewel.glint.opacity(0.13 * pose.sheenStrength)
        gleam.fill(circle(center, CaseSpec.artRadius), with: .conicGradient(
            Gradient(stops: [.init(color: clear, location: 0), .init(color: bright, location: 0.09),
                             .init(color: clear, location: 0.2), .init(color: clear, location: 0.5),
                             .init(color: bright.opacity(0.6), location: 0.6), .init(color: clear, location: 0.72),
                             .init(color: clear, location: 1)]),
            center: center, angle: turn))

        // Inside the print: a mirror band, the clear plastic ring, then the moulded hub.
        var band = circle(center, CaseSpec.printInner)
        band.addPath(circle(center, CaseSpec.clearOuter))
        disc.fill(band, with: .conicGradient(
            Gradient(colors: [Jewel.edgeShade, Jewel.glint.opacity(0.9), Jewel.edge, Jewel.edgeShade, Jewel.lacquerLit, Jewel.edgeShade]),
            center: center, angle: turn), style: FillStyle(eoFill: true))
        var clearRing = circle(center, CaseSpec.clearOuter)
        clearRing.addPath(circle(center, CaseSpec.hubOuter))
        disc.fill(clearRing, with: .color(Jewel.well.opacity(0.82)), style: FillStyle(eoFill: true))
        disc.fill(clearRing, with: .linearGradient(
            Gradient(colors: [Jewel.glass.opacity(0.2), Jewel.glass.opacity(0.02)]),
            startPoint: CGPoint(x: center.x - 0.2, y: -0.2), endPoint: CGPoint(x: center.x + 0.2, y: 0.2)),
                  style: FillStyle(eoFill: true))
        disc.stroke(circle(center, (CaseSpec.clearOuter + CaseSpec.hubOuter) / 2), with: .color(Jewel.glint.opacity(0.16)), lineWidth: 0.006)
        var hub = circle(center, CaseSpec.hubOuter)
        hub.addPath(circle(center, CaseSpec.hubInner))
        disc.fill(hub, with: .linearGradient(
            Gradient(colors: [Jewel.lacquerLit, Jewel.lacquer]),
            startPoint: CGPoint(x: center.x - 0.15, y: -0.15), endPoint: CGPoint(x: center.x + 0.15, y: 0.15)),
                  style: FillStyle(eoFill: true))
        disc.fill(circle(center, CaseSpec.spindleOuter), with: .color(Jewel.tray))
        disc.fill(circle(center, CaseSpec.spindleInner), with: .color(Jewel.well))
        disc.stroke(circle(center, CaseSpec.discRadius), with: .color(Jewel.shadow.opacity(0.45)), lineWidth: 0.008)
    }

    private static func lidFace(_ lid: CaseFrame, pose: CasePose, point: CGFloat, in context: GraphicsContext) {
        let glassRect = CaseSpec.lidGlass
        let rimRect = CaseSpec.lidRim

        // The lid's own thickness, seen on whichever edge faces the viewer.
        var edge = context
        edge.concatenate(lid.side(x: lid.depthX >= 0 ? rimRect.maxX : rimRect.minX))
        edge.fill(Path(CGRect(x: CaseSpec.lidZRimBack, y: rimRect.minY, width: CaseSpec.lidZRimFront - CaseSpec.lidZRimBack, height: rimRect.height)),
                  with: .linearGradient(Gradient(colors: [Jewel.edgeShade, Jewel.edge]),
                                        startPoint: CGPoint(x: CaseSpec.lidZRimBack, y: 0), endPoint: CGPoint(x: CaseSpec.lidZRimFront, y: 0)))
        var under = context
        under.concatenate(lid.cap(y: lid.depthY >= 0 ? rimRect.maxY : rimRect.minY))
        under.fill(Path(CGRect(x: rimRect.minX, y: CaseSpec.lidZRimBack, width: rimRect.width, height: CaseSpec.lidZRimFront - CaseSpec.lidZRimBack)),
                   with: .color(Jewel.edgeShade))

        var glass = context
        glass.concatenate(lid.plane(z: CaseSpec.lidZGlass))
        let pane = Path(glassRect)
        // An open lid turns into the light and shows more of its own surface.
        let swung = min(1, pose.lidAngle)
        glass.fill(pane, with: .color(Jewel.glass.opacity(0.05 + 0.1 * swung)))

        var light = glass
        light.clip(to: pane)
        light.blendMode = .plusLighter
        // A constant wash from the key light, upper left.
        light.fill(pane, with: .linearGradient(
            Gradient(colors: [Jewel.glass.opacity(0.08), Jewel.glass.opacity(0)]),
            startPoint: CGPoint(x: glassRect.minX, y: glassRect.minY), endPoint: CGPoint(x: glassRect.midX + 0.3, y: glassRect.maxY)))
        // The moving band: a broad soft reflection with a tight streak riding beside it.
        let axis = CGVector(dx: 0.876, dy: 0.482)
        let middle = CGPoint(x: glassRect.midX, y: glassRect.midY)
        func band(at offset: Double, width: Double, alpha: Double) {
            let from = CGPoint(x: middle.x + axis.dx * (offset - width), y: middle.y + axis.dy * (offset - width))
            let to = CGPoint(x: middle.x + axis.dx * (offset + width), y: middle.y + axis.dy * (offset + width))
            let peak = Jewel.glint.opacity(alpha * pose.sheenStrength)
            light.fill(pane, with: .linearGradient(
                Gradient(stops: [.init(color: peak.opacity(0), location: 0), .init(color: peak, location: 0.5),
                                 .init(color: peak.opacity(0), location: 1)]),
                startPoint: from, endPoint: to))
        }
        band(at: pose.sheen, width: 0.62, alpha: 0.12)
        band(at: pose.sheen + 0.5, width: 0.16, alpha: 0.09)

        // The moulded step just inside the rim: lit on the key side, shaded on the other.
        let step = glassRect.insetBy(dx: 0.045, dy: 0.045)
        var lit = Path()
        lit.move(to: CGPoint(x: step.minX, y: step.maxY))
        lit.addLine(to: CGPoint(x: step.minX, y: step.minY))
        lit.addLine(to: CGPoint(x: step.maxX, y: step.minY))
        var shaded = Path()
        shaded.move(to: CGPoint(x: step.maxX, y: step.minY))
        shaded.addLine(to: CGPoint(x: step.maxX, y: step.maxY))
        shaded.addLine(to: CGPoint(x: step.minX, y: step.maxY))
        let glassPlane = lid.plane(z: CaseSpec.lidZGlass)
        context.stroke(lit.applying(glassPlane), with: .color(Jewel.glint.opacity(0.16)), lineWidth: 1)
        context.stroke(shaded.applying(glassPlane), with: .color(Jewel.shadow.opacity(0.35)), lineWidth: 1)

        var rim = context
        rim.concatenate(lid.plane(z: CaseSpec.lidZRimFront))
        rim.fill(ring(rimRect, thickness: CaseSpec.rim), with: metal(rimRect), style: FillStyle(eoFill: true))
        var tabs = Path()
        for y in [-0.84, 0.84] as [CGFloat] { tabs.addRect(CGRect(x: 0.01, y: y - 0.0375, width: 0.17, height: 0.075)) }
        for y in [-0.55, 0.55] as [CGFloat] { tabs.addRect(CGRect(x: 2.0525, y: y - 0.05, width: 0.035, height: 0.1)) }
        rim.fill(tabs, with: metal(rimRect))

        // Edge light: the top and hinge edges catch the key, and a glint rides the top edge.
        let transform = lid.plane(z: CaseSpec.lidZRimFront)
        var top = Path()
        top.move(to: CGPoint(x: rimRect.minX, y: rimRect.minY))
        top.addLine(to: CGPoint(x: rimRect.maxX, y: rimRect.minY))
        var hinge = Path()
        hinge.move(to: CGPoint(x: rimRect.minX, y: rimRect.minY))
        hinge.addLine(to: CGPoint(x: rimRect.minX, y: rimRect.maxY))
        context.stroke(top.applying(transform), with: .color(Jewel.glint.opacity(0.5)), lineWidth: 1)
        context.stroke(hinge.applying(transform), with: .color(Jewel.glint.opacity(0.22)), lineWidth: 1)
        let glintX = rimRect.midX + CGFloat(pose.sheen) * 0.8
        let left = CGPoint(x: glintX - 0.45, y: rimRect.minY).applying(transform)
        let right = CGPoint(x: glintX + 0.45, y: rimRect.minY).applying(transform)
        var spark = Path()
        spark.move(to: CGPoint(x: max(rimRect.minX, glintX - 0.45), y: rimRect.minY + point * 0.5))
        spark.addLine(to: CGPoint(x: min(rimRect.maxX, glintX + 0.45), y: rimRect.minY + point * 0.5))
        let hot = Jewel.glint.opacity(0.95 * pose.sheenStrength)
        context.stroke(spark.applying(transform), with: .linearGradient(
            Gradient(colors: [hot.opacity(0), hot, hot.opacity(0)]), startPoint: left, endPoint: right),
                       style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    // MARK: Reflection

    /// The case mirrored in the glossy stage floor, fading with distance from the floor.
    static func drawReflection(_ pose: CasePose, cover: Image?, in context: GraphicsContext, floor: Color) {
        let mirror = pose.frame.reflected(gap: pose.lift)
        let fade = CaseSpec.height * 0.5
        let top = -CaseSpec.height / 2
        let visible = CGRect(x: -CaseSpec.width / 2 - 0.02, y: CaseSpec.height / 2 - fade, width: CaseSpec.width + 0.04, height: fade + 0.01)

        var image = context
        image.opacity = 0.26 * (1 - 0.45 * Double(min(1, pose.lift / CGFloat(CaseSpec.liftChosen)))) * (1 - pose.dim)
        var clipped = image
        clipped.concatenate(mirror.plane(z: CaseSpec.zTray))
        clipped.clip(to: Path(visible))
        let trayRect = CGRect(x: -CaseSpec.traySize.width / 2, y: -CaseSpec.traySize.height / 2,
                              width: CaseSpec.traySize.width, height: CaseSpec.traySize.height)
        clipped.fill(Path(trayRect), with: .color(Jewel.trayLit))
        clipped.fill(Path(CaseSpec.lacquer), with: .color(Jewel.lacquerLit))
        var art = clipped
        var annulus = circle(CaseSpec.discCenter, CaseSpec.artRadius)
        annulus.addPath(circle(CaseSpec.discCenter, CaseSpec.printInner))
        art.clip(to: annulus, style: FillStyle(eoFill: true))
        let scale = 2 * CaseSpec.artRadius / labelSide
        art.translateBy(x: CaseSpec.discCenter.x - CaseSpec.artRadius, y: CaseSpec.discCenter.y - CaseSpec.artRadius)
        art.scaleBy(x: scale, y: scale)
        drawLabel(art, title: nil, cover: cover)
        let body = CGRect(x: -CaseSpec.width / 2, y: top, width: CaseSpec.width, height: CaseSpec.height)
        clipped.fill(ring(body, thickness: CaseSpec.rim), with: .color(Jewel.edgeShade), style: FillStyle(eoFill: true))

        // Falls off toward the far edge of the mirror image, which is furthest from the floor.
        var veil = context
        veil.concatenate(mirror.plane(z: CaseSpec.zTray))
        veil.fill(Path(visible.insetBy(dx: -0.05, dy: -0.02)), with: .linearGradient(
            Gradient(stops: [.init(color: floor, location: 0), .init(color: floor.opacity(0.75), location: 0.45),
                             .init(color: floor.opacity(0.1), location: 1)]),
            startPoint: CGPoint(x: 0, y: visible.minY), endPoint: CGPoint(x: 0, y: visible.maxY)))
    }

    // MARK: Pieces

    private static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// A rectangular frame; fill with the even-odd rule.
    private static func ring(_ rect: CGRect, thickness: CGFloat) -> Path {
        var path = Path(rect)
        path.addRect(rect.insetBy(dx: thickness, dy: thickness))
        return path
    }

    /// Brushed edge colour lit from the upper left.
    private static func metal(_ rect: CGRect) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [Jewel.edge, Jewel.edgeShade]),
                        startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY))
    }
}
