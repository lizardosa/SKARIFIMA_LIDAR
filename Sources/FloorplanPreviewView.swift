import SwiftUI

struct FloorplanPreviewView: View {
    let room: SkarifimaRoom

    var body: some View {
        Canvas { context, size in
            guard !room.vertices.isEmpty else { return }

            let xs = room.vertices.map(\.x)
            let ys = room.vertices.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(),
                  let minY = ys.min(), let maxY = ys.max() else { return }

            let spanX = CGFloat(max(0.5, maxX - minX))
            let spanY = CGFloat(max(0.5, maxY - minY))
            let pad: CGFloat = 24
            let drawW = max(1, size.width - pad * 2)
            let drawH = max(1, size.height - pad * 2)
            let scale = min(drawW / spanX, drawH / spanY)

            let offsetX = (size.width - spanX * scale) / 2.0
            let offsetY = (size.height - spanY * scale) / 2.0

            func map(_ x: Double, _ y: Double) -> CGPoint {
                // Flip Y so +Y goes upward on screen.
                CGPoint(
                    x: offsetX + CGFloat(x - minX) * scale,
                    y: size.height - (offsetY + CGFloat(y - minY) * scale)
                )
            }

            let vMap = Dictionary(uniqueKeysWithValues: room.vertices.map { ($0.id, $0) })

            // Light filled room polygon
            var fillPath = Path()
            for (idx, v) in room.vertices.enumerated() {
                let p = map(v.x, v.y)
                if idx == 0 { fillPath.move(to: p) } else { fillPath.addLine(to: p) }
            }
            if room.vertices.count >= 3 {
                fillPath.closeSubpath()
                context.fill(fillPath, with: .color(Color.gray.opacity(0.08)))
            }

            // Walls (dashed muted style to indicate unverified LiDAR geometry)
            let wallStyle = StrokeStyle(lineWidth: 3, lineCap: .round, dash: [8, 4])
            for w in room.walls {
                guard let v1 = vMap[w.from], let v2 = vMap[w.to] else { continue }
                var path = Path()
                path.move(to: map(v1.x, v1.y))
                path.addLine(to: map(v2.x, v2.y))
                context.stroke(path, with: .color(Color.primary.opacity(0.75)), style: wallStyle)
            }

            // Openings (doors orange, windows blue)
            let wMap = Dictionary(uniqueKeysWithValues: room.walls.map { ($0.id, $0) })
            for op in room.openings {
                guard let w = wMap[op.wallId],
                      let v1 = vMap[w.from], let v2 = vMap[w.to] else { continue }
                let len = hypot(v2.x - v1.x, v2.y - v1.y)
                guard len > 1e-4 else { continue }
                let t1 = max(0, min(1, op.startDist / len))
                let t2 = max(t1, min(1, op.endDist / len))
                let p1 = map(v1.x + (v2.x - v1.x) * t1, v1.y + (v2.y - v1.y) * t1)
                let p2 = map(v1.x + (v2.x - v1.x) * t2, v1.y + (v2.y - v1.y) * t2)
                var path = Path()
                path.move(to: p1)
                path.addLine(to: p2)
                let color: Color = op.kind == "window" ? .cyan : .orange
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 6, lineCap: .butt))
            }

            // Corners
            for v in room.vertices {
                let p = map(v.x, v.y)
                let r: CGFloat = 4
                let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: rect), with: .color(.accentColor))
            }
        }
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
