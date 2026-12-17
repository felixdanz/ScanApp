import CoreGraphics
import Foundation

/// A rectangle on the scanned page that can be rotated.
///
/// Measured in points (1/72 inch) from the page's top-left corner, with y pointing down.
/// Because it is a physical position on the glass, a selection drawn on the low-res
/// preview lands on the same spot of the full scan, whatever its resolution.
struct CropSelection: Equatable {
    var center: CGPoint
    var size: CGSize
    /// Radians, clockwise on screen.
    var angle: Double = 0

    /// Smallest edge allowed while drawing or resizing (a quarter inch).
    static let minimumSize: CGFloat = 18

    /// Converts a point given relative to the center in the selection's own (unrotated) frame to page points.
    func toPage(_ local: CGPoint) -> CGPoint {
        let c = cos(angle), s = sin(angle)
        return CGPoint(x: center.x + local.x * c - local.y * s,
                       y: center.y + local.x * s + local.y * c)
    }

    /// Converts a page point into the selection's own frame, relative to its center.
    func toLocal(_ page: CGPoint) -> CGPoint {
        let c = cos(angle), s = sin(angle)
        let dx = page.x - center.x, dy = page.y - center.y
        return CGPoint(x: dx * c + dy * s, y: -dx * s + dy * c)
    }

    func contains(_ page: CGPoint) -> Bool {
        let p = toLocal(page)
        return abs(p.x) <= size.width / 2 && abs(p.y) <= size.height / 2
    }

    /// Corners in page points: top-left, top-right, bottom-right, bottom-left.
    var corners: [CGPoint] {
        let w = size.width / 2, h = size.height / 2
        return [CGPoint(x: -w, y: -h), CGPoint(x: w, y: -h), CGPoint(x: w, y: h), CGPoint(x: -w, y: h)].map(toPage)
    }

    /// Moves one edge or corner to `point` while the opposite edge or corner stays put.
    /// `handleX` / `handleY` are -1, 0 or 1 and say which edge is being dragged
    /// (-1 = left/top, 1 = right/bottom, 0 = that axis does not change).
    func resized(handleX: CGFloat, handleY: CGFloat, to point: CGPoint) -> CropSelection {
        let q = toLocal(point)
        var newSize = size
        var newCenter = CGPoint.zero // in the old local frame
        if handleX != 0 {
            let anchor = -handleX * size.width / 2
            newSize.width = max(Self.minimumSize, handleX * (q.x - anchor))
            newCenter.x = anchor + handleX * newSize.width / 2
        }
        if handleY != 0 {
            let anchor = -handleY * size.height / 2
            newSize.height = max(Self.minimumSize, handleY * (q.y - anchor))
            newCenter.y = anchor + handleY * newSize.height / 2
        }
        return CropSelection(center: toPage(newCenter), size: newSize, angle: angle)
    }

    /// Keeps angles tidy: snaps to 0°/90°/180°/270° when within 2°, or to 15° steps when `toSteps` is on.
    static func snapped(_ angle: Double, toSteps: Bool) -> Double {
        let a = remainder(angle, 2 * Double.pi)
        if toSteps {
            let step = Double.pi / 12
            return remainder((a / step).rounded() * step, 2 * Double.pi)
        }
        let quarter = Double.pi / 2
        let nearest = (a / quarter).rounded() * quarter
        if abs(a - nearest) < 2 * Double.pi / 180 {
            return remainder(nearest, 2 * Double.pi)
        }
        return a
    }
}
