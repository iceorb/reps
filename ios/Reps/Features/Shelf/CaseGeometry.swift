import SwiftUI

/// Jewel-case dimensions in the web model's units (`case-model.js`): x right, y down, z toward
/// the viewer, origin at the case centre.
enum CaseSpec {
    static let width: CGFloat = 2.12
    static let height: CGFloat = 1.89
    static let rim: CGFloat = 0.021

    static let zBack: CGFloat = -0.1035
    static let zBaseRimBack: CGFloat = -0.0665
    static let zBaseRimFront: CGFloat = -0.0215
    static let zTray: CGFloat = 0.0045
    static let zDisc: CGFloat = 0.032
    static let zLacquer: CGFloat = 0.0645
    static let zRidge: CGFloat = 0.0755
    static let zFront: CGFloat = 0.1175

    static let traySize = CGSize(width: 2.04, height: 1.82)
    static let lacquer = CGRect(x: -1.0385, y: -0.925, width: 0.135, height: 1.85)

    static let discCenter = CGPoint(x: 0.066, y: 0)
    static let discRadius: CGFloat = 0.885
    static let artRadius: CGFloat = 0.868
    static let printInner: CGFloat = 0.235
    static let clearOuter: CGFloat = 0.212
    static let hubOuter: CGFloat = 0.151
    static let hubInner: CGFloat = 0.109
    static let spindleOuter: CGFloat = 0.103
    static let spindleInner: CGFloat = 0.076

    /// Lid coordinates start at the hinge axis.
    static let hingeX: CGFloat = -1.047
    static let hingeZ: CGFloat = 0.083
    static let lidGlass = CGRect(x: 0, y: -0.93, width: 2.1, height: 1.86)
    static let lidRim = CGRect(x: -0.012, y: -0.9485, width: 2.12, height: 1.897)
    static let lidZGlass: CGFloat = 0.015
    static let lidZRimBack: CGFloat = -0.0105
    static let lidZRimFront: CGFloat = 0.0345

    static let spineInsert = CGRect(x: -0.0615, y: -0.89, width: 0.115, height: 1.78)

    /// Web pose: `rotation.set(-.16, chosen ? -.3 : -.52, -.055, 'YXZ')`.
    static let pitch = -0.16
    static let yaw = -0.52
    static let yawChosen = -0.3
    static let roll = -0.055
    static let liftChosen = 0.16
    static let depthChosen = 0.48
    static let depthStep = 0.385
}

/// An orthographic view of one rigid body: because the web camera is orthographic, every
/// plane of the case maps to the screen with a plain affine transform.
struct CaseFrame {
    let origin: CGPoint
    let ex: CGVector
    let ey: CGVector
    let ez: CGVector
    /// Depth (toward the viewer) gained per unit along each local axis.
    let depthX: Double
    let depthY: Double
    let depthZ: Double
    let unit: CGFloat

    init(origin: CGPoint, ex: CGVector, ey: CGVector, ez: CGVector, depthX: Double, depthY: Double, depthZ: Double, unit: CGFloat) {
        self.origin = origin; self.ex = ex; self.ey = ey; self.ez = ez
        self.depthX = depthX; self.depthY = depthY; self.depthZ = depthZ; self.unit = unit
    }

    /// `yaw`/`pitch`/`roll` are three.js Euler angles in 'YXZ' order; `unit` is points per unit.
    init(origin: CGPoint, yaw: Double, pitch: Double, roll: Double, unit: CGFloat) {
        let cr = cos(roll), sr = sin(roll), cp = cos(pitch), sp = sin(pitch), cw = cos(yaw), sw = sin(yaw)
        let x = (cr * cw + sr * sp * sw, sr * cp, -cr * sw + sr * sp * cw)
        let yUp = (-sr * cw + cr * sp * sw, cr * cp, sr * sw + cr * sp * cw)
        let z = (cp * sw, -sp, cp * cw)
        self.init(origin: origin,
                  ex: CGVector(dx: x.0 * unit, dy: -x.1 * unit),
                  ey: CGVector(dx: -yUp.0 * unit, dy: yUp.1 * unit),
                  ez: CGVector(dx: z.0 * unit, dy: -z.1 * unit),
                  depthX: x.2, depthY: -yUp.2, depthZ: z.2, unit: unit)
    }

    func point(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat = 0) -> CGPoint {
        CGPoint(x: origin.x + ex.dx * x + ey.dx * y + ez.dx * z,
                y: origin.y + ex.dy * x + ey.dy * y + ez.dy * z)
    }

    /// Maps local (x, y) on the plane at depth `z`.
    func plane(z: CGFloat) -> CGAffineTransform {
        CGAffineTransform(a: ex.dx, b: ex.dy, c: ey.dx, d: ey.dy,
                          tx: origin.x + ez.dx * z, ty: origin.y + ez.dy * z)
    }

    /// Maps (z, y) on the side face at `x`.
    func side(x: CGFloat) -> CGAffineTransform {
        CGAffineTransform(a: ez.dx, b: ez.dy, c: ey.dx, d: ey.dy,
                          tx: origin.x + ex.dx * x, ty: origin.y + ex.dy * x)
    }

    /// Maps (x, z) on the face at `y`.
    func cap(y: CGFloat) -> CGAffineTransform {
        CGAffineTransform(a: ex.dx, b: ex.dy, c: ez.dx, d: ez.dy,
                          tx: origin.x + ey.dx * y, ty: origin.y + ey.dy * y)
    }

    /// The same body swung open by `angle` about a vertical hinge at local (`x`, `z`).
    func hinged(x: CGFloat, z: CGFloat, angle: Double) -> CaseFrame {
        let c = CGFloat(cos(angle)), s = CGFloat(sin(angle))
        return CaseFrame(origin: point(x, 0, z),
                         ex: CGVector(dx: ex.dx * c + ez.dx * s, dy: ex.dy * c + ez.dy * s),
                         ey: ey,
                         ez: CGVector(dx: ez.dx * c - ex.dx * s, dy: ez.dy * c - ex.dy * s),
                         depthX: depthX * cos(angle) + depthZ * sin(angle), depthY: depthY,
                         depthZ: depthZ * cos(angle) - depthX * sin(angle), unit: unit)
    }

    /// Mirror image in a floor `gap` below the bottom edge (the floor is square to the case).
    func reflected(gap: CGFloat) -> CaseFrame {
        let drop = CaseSpec.height + 2 * gap
        return CaseFrame(origin: CGPoint(x: origin.x + ey.dx * drop, y: origin.y + ey.dy * drop),
                         ex: ex, ey: CGVector(dx: -ey.dx, dy: -ey.dy), ez: ez,
                         depthX: depthX, depthY: -depthY, depthZ: depthZ, unit: unit)
    }
}

/// How the diagonal row sits in a stage of a given size. Recomputed on every size change, so
/// the fan reflows live while a split divider moves.
struct ShelfLayout: Equatable {
    let size: CGSize
    /// Height at the top kept clear for controls floating over the stage.
    let topInset: CGFloat
    /// Points per model unit.
    let unit: CGFloat
    /// Offset between neighbouring cases, in units (x right, y up).
    let stepX: CGFloat
    let stepY: CGFloat
    /// Extra room, in cases, opened either side of the centre so a tight row never covers
    /// the centred case's title.
    let clearance: Double
    let origin: CGPoint

    init(size: CGSize, topInset: CGFloat = 0) {
        self.size = size
        self.topInset = topInset
        let height = max(0, size.height - topInset)
        let wide = min(1, max(0, (size.width - 380) / 440))
        stepX = 1.5 + (1.82 - 1.5) * wide
        stepY = 0.5 + (0.34 - 0.5) * wide
        clearance = 0.17 * Double(1 - wide)
        // Narrow stages show the centre case and its neighbours; wide ones about five across.
        unit = max(20, min(height / 3.45, size.width / (3.8 + 4.4 * wide), 190))
        origin = CGPoint(x: size.width / 2, y: topInset + height / 2 + 0.05 * unit)
    }

    /// Where a case `offset` cases from the centre sits along the row.
    func station(_ offset: Double) -> Double { offset + clearance * tanh(1.4 * offset) }

    /// Finger travel that moves the centred case one place, so it tracks the touch exactly.
    var stepPoints: CGFloat { stepX * unit * CGFloat(1 + 1.4 * clearance) }

    /// Cases to draw on each side of the centre.
    var reach: Int { Int((size.width / 2 / max(1, stepX * unit)).rounded(.up)) + 2 }
}

/// Everything the renderer needs for one case this frame.
struct CasePose {
    let index: Int
    /// Signed distance from the centre detent, in cases.
    let offset: Double
    let depth: Double
    let frame: CaseFrame
    let lid: CaseFrame
    let lidAngle: Double
    /// Height above the floor in units; opens a gap to the reflection.
    let lift: CGFloat
    /// 0...1 how far this case is the chosen one; picks the full-resolution cover.
    let chosen: Double
    /// 0...1 selection highlight, used in place of the lift under Reduce Motion.
    let glow: Double
    let dim: Double
    let pressed: Double
    /// Where the specular band sits on the lid, in units along its diagonal.
    let sheen: Double
    let sheenStrength: Double

    /// Location on the closed lid in lid units, or nil when `point` misses the case.
    func hit(_ point: CGPoint) -> CGPoint? {
        let local = point.applying(lid.plane(z: CaseSpec.lidZRimFront).inverted())
        return CaseSpec.lidRim.insetBy(dx: -0.03, dy: -0.03).contains(local) ? local : nil
    }
}
