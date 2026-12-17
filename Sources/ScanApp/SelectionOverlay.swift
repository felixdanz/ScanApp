import AppKit
import SwiftUI

/// Draws the area selection over the scan and lets the user draw, move, resize and rotate it.
///
/// - Drag anywhere outside the selection to draw a new one.
/// - Drag inside it to move it.
/// - Drag one of the eight round handles to resize it.
/// - Drag the knob above the top edge to rotate it (snaps to straight near 0°/90°; Shift = 15° steps).
struct SelectionOverlay: View {
    @Binding var selection: CropSelection?
    /// The page size in points (1/72 inch).
    let pageSize: CGSize
    /// Where the scan is drawn, in this view's coordinates.
    let imageFrame: CGRect

    @State private var drag: DragKind?

    private struct Handle: Equatable {
        let x: CGFloat // -1 left, 0 middle, 1 right
        let y: CGFloat // -1 top, 0 middle, 1 bottom
    }

    private static let handles: [Handle] = [
        Handle(x: -1, y: -1), Handle(x: 0, y: -1), Handle(x: 1, y: -1),
        Handle(x: 1, y: 0), Handle(x: 1, y: 1), Handle(x: 0, y: 1),
        Handle(x: -1, y: 1), Handle(x: -1, y: 0)
    ]

    private enum DragKind {
        case create(start: CGPoint)
        case move(original: CropSelection, start: CGPoint)
        case resize(original: CropSelection, handle: Handle)
        case rotate(original: CropSelection, startAngle: Double)
    }

    private enum Hit {
        case rotateKnob
        case handle(Handle)
        case inside
        case outside
    }

    private let handleRadius: CGFloat = 5
    private let hitRadius: CGFloat = 9
    private let knobDistance: CGFloat = 28 // view points above the top edge

    var body: some View {
        Canvas { context, _ in
            guard let selection else { return }
            draw(selection, in: &context)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged(dragChanged)
                .onEnded { _ in drag = nil }
        )
        .onContinuousHover { phase in
            switch phase {
            case .active(let location): cursor(for: hitTest(location), at: location).set()
            case .ended: NSCursor.arrow.set()
            }
        }
    }

    // MARK: - Coordinates

    /// View points per page point.
    private var scale: CGFloat {
        pageSize.width > 0 ? imageFrame.width / pageSize.width : 1
    }

    private func toView(_ page: CGPoint) -> CGPoint {
        CGPoint(x: imageFrame.minX + page.x * scale, y: imageFrame.minY + page.y * scale)
    }

    private func toPage(_ view: CGPoint) -> CGPoint {
        CGPoint(x: (view.x - imageFrame.minX) / scale, y: (view.y - imageFrame.minY) / scale)
    }

    private func clampedToPage(_ page: CGPoint) -> CGPoint {
        CGPoint(x: min(max(page.x, 0), pageSize.width), y: min(max(page.y, 0), pageSize.height))
    }

    private func handlePoint(_ handle: Handle, of selection: CropSelection) -> CGPoint {
        toView(selection.toPage(CGPoint(x: handle.x * selection.size.width / 2,
                                        y: handle.y * selection.size.height / 2)))
    }

    /// The middle of the top edge and the rotation knob above it, in view coordinates.
    private func knob(of selection: CropSelection) -> (stem: CGPoint, knob: CGPoint) {
        let topMid = toView(selection.toPage(CGPoint(x: 0, y: -selection.size.height / 2)))
        // The selection's "up" direction, rotated with it.
        let up = CGPoint(x: sin(selection.angle), y: -cos(selection.angle))
        return (topMid, CGPoint(x: topMid.x + up.x * knobDistance, y: topMid.y + up.y * knobDistance))
    }

    // MARK: - Drawing

    private func draw(_ selection: CropSelection, in context: inout GraphicsContext) {
        var outline = Path()
        outline.addLines(selection.corners.map(toView))
        outline.closeSubpath()

        // Dim the part of the scan that will not be saved.
        var dimmed = context
        dimmed.clip(to: Path(imageFrame))
        var outside = Path(imageFrame)
        outside.addPath(outline)
        dimmed.fill(outside, with: .color(.black.opacity(0.45)), style: FillStyle(eoFill: true))

        context.stroke(outline, with: .color(.white), lineWidth: 3)
        context.stroke(outline, with: .color(.accentColor), lineWidth: 1.5)

        let (stem, knobPoint) = knob(of: selection)
        var stemPath = Path()
        stemPath.move(to: stem)
        stemPath.addLine(to: knobPoint)
        context.stroke(stemPath, with: .color(.white), lineWidth: 3)
        context.stroke(stemPath, with: .color(.accentColor), lineWidth: 1.5)

        for handle in Self.handles {
            let circle = circlePath(at: handlePoint(handle, of: selection), radius: handleRadius)
            context.fill(circle, with: .color(.white))
            context.stroke(circle, with: .color(.accentColor), lineWidth: 1.5)
        }

        let knobCircle = circlePath(at: knobPoint, radius: handleRadius + 1.5)
        context.fill(knobCircle, with: .color(.accentColor))
        context.stroke(knobCircle, with: .color(.white), lineWidth: 1.5)
    }

    private func circlePath(at center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    // MARK: - Interaction

    private func hitTest(_ location: CGPoint) -> Hit {
        guard let selection else { return .outside }
        if distance(location, knob(of: selection).knob) <= hitRadius + 2 { return .rotateKnob }
        for handle in Self.handles where distance(location, handlePoint(handle, of: selection)) <= hitRadius {
            return .handle(handle)
        }
        return selection.contains(toPage(location)) ? .inside : .outside
    }

    private func dragChanged(_ value: DragGesture.Value) {
        let point = toPage(value.location)
        if drag == nil {
            drag = beginDrag(at: value.startLocation)
        }
        guard let drag else { return }

        switch drag {
        case .create(let start):
            let a = start, b = clampedToPage(point)
            let size = CGSize(width: abs(b.x - a.x), height: abs(b.y - a.y))
            if size.width >= CropSelection.minimumSize && size.height >= CropSelection.minimumSize {
                selection = CropSelection(center: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), size: size)
            } else {
                selection = nil
            }

        case .move(let original, let start):
            var moved = original
            moved.center = CGPoint(x: original.center.x + point.x - start.x,
                                   y: original.center.y + point.y - start.y)
            selection = moved

        case .resize(let original, let handle):
            selection = original.resized(handleX: handle.x, handleY: handle.y, to: point)

        case .rotate(let original, let startAngle):
            let now = atan2(point.y - original.center.y, point.x - original.center.x)
            var rotated = original
            rotated.angle = CropSelection.snapped(original.angle + now - startAngle,
                                                  toSteps: NSEvent.modifierFlags.contains(.shift))
            selection = rotated
        }
    }

    private func beginDrag(at location: CGPoint) -> DragKind {
        let start = toPage(location)
        guard let selection else { return .create(start: clampedToPage(start)) }
        switch hitTest(location) {
        case .rotateKnob:
            return .rotate(original: selection,
                           startAngle: atan2(start.y - selection.center.y, start.x - selection.center.x))
        case .handle(let handle):
            return .resize(original: selection, handle: handle)
        case .inside:
            return .move(original: selection, start: start)
        case .outside:
            return .create(start: clampedToPage(start))
        }
    }

    private func cursor(for hit: Hit, at location: CGPoint) -> NSCursor {
        switch hit {
        case .rotateKnob, .handle: return .pointingHand
        case .inside: return .openHand
        case .outside: return imageFrame.contains(location) ? .crosshair : .arrow
        }
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
