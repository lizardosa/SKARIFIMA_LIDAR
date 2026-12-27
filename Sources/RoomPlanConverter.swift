import Foundation
import RoomPlan
import simd

/// Converts Apple RoomPlan `CapturedRoom` into a minimal `SKARIFIMA_APP`
/// `schemaVersion: 2` sketch.
///
/// Only rough polygon geometry (vertices, walls) and rough door/window
/// positions along walls are kept. All measured fields (`measuredLength`,
/// `clearHeight`, `floorLevel`, `sill`, `height`) remain explicitly `nil`
/// (encoded as JSON `null`) pending real Leica DISTO D2 verification.
enum RoomPlanConverter {

    private struct Point2D {
        var x: Double
        var y: Double

        func distance(to other: Point2D) -> Double {
            hypot(x - other.x, y - other.y)
        }
    }

    private struct RawWall {
        let id: UUID
        let start: Point2D
        let end: Point2D
        let thickness: Double
    }

    private struct RawOpening {
        let kind: String // "door" | "window"
        let center: Point2D
        let halfWidth: Double
        let parentWallId: UUID?
    }

    static func convert(capturedRoom: CapturedRoom, title: String) -> SkarifimaProject {
        let rawWalls: [RawWall] = capturedRoom.walls.compactMap { surface in
            let halfLen = Double(surface.dimensions.x) / 2.0
            guard halfLen >= 0.05 else { return nil }

            let t = surface.transform
            let center3 = SIMD3<Double>(Double(t.columns.3.x), Double(t.columns.3.y), Double(t.columns.3.z))
            let xAxis3 = SIMD3<Double>(Double(t.columns.0.x), Double(t.columns.0.y), Double(t.columns.0.z))

            // Top-down projection: X -> +X, -Z -> +Y (keeps right-handed orientation).
            let rawDirLen = hypot(xAxis3.x, -xAxis3.z)
            guard rawDirLen > 1e-4 else { return nil }
            let dx = xAxis3.x / rawDirLen
            let dy = -xAxis3.z / rawDirLen

            let cx = center3.x
            let cy = -center3.z
            let start = Point2D(x: cx - dx * halfLen, y: cy - dy * halfLen)
            let end = Point2D(x: cx + dx * halfLen, y: cy + dy * halfLen)

            let rawThick = Double(surface.dimensions.z)
            let thickness = rawThick >= 0.05 ? round2(rawThick) : 0.25

            return RawWall(id: surface.identifier, start: start, end: end, thickness: thickness)
        }

        // Collect doors, windows, and generic openings (mapped as door if unspecified).
        var rawOpenings: [RawOpening] = []
        for s in capturedRoom.doors {
            rawOpenings.append(makeRawOpening(surface: s, kind: "door"))
        }
        for s in capturedRoom.windows {
            rawOpenings.append(makeRawOpening(surface: s, kind: "window"))
        }
        for s in capturedRoom.openings {
            rawOpenings.append(makeRawOpening(surface: s, kind: "door"))
        }

        let room = buildRoom(rawWalls: rawWalls, rawOpenings: rawOpenings, name: "Χώρος 1")
        return SkarifimaProject(
            title: title,
            location: "Μήλος",
            rooms: [room]
        )
    }

    private static func makeRawOpening(surface: CapturedRoom.Surface, kind: String) -> RawOpening {
        let t = surface.transform
        let center = Point2D(x: Double(t.columns.3.x), y: -Double(t.columns.3.z))
        let halfWidth = max(0.15, Double(surface.dimensions.x) / 2.0)
        return RawOpening(
            kind: kind,
            center: center,
            halfWidth: halfWidth,
            parentWallId: surface.parentIdentifier
        )
    }

    private static func buildRoom(rawWalls: [RawWall], rawOpenings: [RawOpening], name: String) -> SkarifimaRoom {
        guard !rawWalls.isEmpty else {
            return SkarifimaRoom(
                name: name,
                notes: "Δεν εντοπίστηκαν τοίχοι από το LiDAR.",
                vertices: [],
                walls: [],
                openings: []
            )
        }

        // 1. Cluster nearby wall endpoints into shared corner vertices (0.30 m tolerance).
        let tolerance = 0.30
        var clusters: [[Point2D]] = []
        func assignCluster(_ p: Point2D) {
            var bestIdx: Int?
            var bestDist = tolerance
            for (idx, pts) in clusters.enumerated() {
                let cx = pts.reduce(0.0) { $0 + $1.x } / Double(pts.count)
                let cy = pts.reduce(0.0) { $0 + $1.y } / Double(pts.count)
                let d = p.distance(to: Point2D(x: cx, y: cy))
                if d < bestDist {
                    bestDist = d
                    bestIdx = idx
                }
            }
            if let idx = bestIdx {
                clusters[idx].append(p)
            } else {
                clusters.append([p])
            }
        }

        for w in rawWalls {
            assignCluster(w.start)
            assignCluster(w.end)
        }

        var corners = clusters.map { pts in
            Point2D(
                x: pts.reduce(0.0) { $0 + $1.x } / Double(pts.count),
                y: pts.reduce(0.0) { $0 + $1.y } / Double(pts.count)
            )
        }

        // 2. Shift coordinates so bounding box starts at (0, 0).
        let minX = corners.map(\.x).min() ?? 0.0
        let minY = corners.map(\.y).min() ?? 0.0
        corners = corners.map { Point2D(x: $0.x - minX, y: $0.y - minY) }
        let shiftedWalls = rawWalls.map {
            RawWall(
                id: $0.id,
                start: Point2D(x: $0.start.x - minX, y: $0.start.y - minY),
                end: Point2D(x: $0.end.x - minX, y: $0.end.y - minY),
                thickness: $0.thickness
            )
        }
        let shiftedOpenings = rawOpenings.map {
            RawOpening(
                kind: $0.kind,
                center: Point2D(x: $0.center.x - minX, y: $0.center.y - minY),
                halfWidth: $0.halfWidth,
                parentWallId: $0.parentWallId
            )
        }

        // 3. Order vertices cyclically (CCW around centroid) for clean polygon & DXF.
        let centroidX = corners.reduce(0.0) { $0 + $1.x } / Double(corners.count)
        let centroidY = corners.reduce(0.0) { $0 + $1.y } / Double(corners.count)
        var orderedCorners = corners.sorted { a, b in
            atan2(a.y - centroidY, a.x - centroidX) < atan2(b.y - centroidY, b.x - centroidX)
        }

        // 3b. Auto-align: rotate room so the longest wall sits horizontally.
        var rotAngle = 0.0
        if orderedCorners.count >= 2 {
            var bestLen = -1.0
            let segCount = orderedCorners.count >= 3 ? orderedCorners.count : 1
            for i in 0..<segCount {
                let a = orderedCorners[i]
                let b = orderedCorners[(i + 1) % orderedCorners.count]
                let len = a.distance(to: b)
                if len > bestLen {
                    bestLen = len
                    rotAngle = atan2(b.y - a.y, b.x - a.x)
                }
            }
        }
        let cosA = cos(-rotAngle)
        let sinA = sin(-rotAngle)
        func rotate(_ p: Point2D) -> Point2D {
            Point2D(x: p.x * cosA - p.y * sinA, y: p.x * sinA + p.y * cosA)
        }

        var rotatedCorners = orderedCorners.map(rotate)
        let rMinX = rotatedCorners.map(\.x).min() ?? 0.0
        let rMinY = rotatedCorners.map(\.y).min() ?? 0.0
        func align(_ p: Point2D) -> Point2D {
            let r = rotate(p)
            return Point2D(x: r.x - rMinX, y: r.y - rMinY)
        }

        rotatedCorners = rotatedCorners.map { Point2D(x: $0.x - rMinX, y: $0.y - rMinY) }
        let alignedWalls = shiftedWalls.map {
            RawWall(id: $0.id, start: align($0.start), end: align($0.end), thickness: $0.thickness)
        }
        let alignedOpenings = shiftedOpenings.map {
            RawOpening(kind: $0.kind, center: align($0.center), halfWidth: $0.halfWidth, parentWallId: $0.parentWallId)
        }

        let vertices = rotatedCorners.enumerated().map { idx, pt in
            RoomVertex(id: "v\(idx)", x: round2(pt.x), y: round2(pt.y))
        }

        guard vertices.count >= 2 else {
            return SkarifimaRoom(
                name: name,
                notes: "Αρχικό σκαρίφημα LiDAR — ανεπαρκείς γωνίες.",
                vertices: vertices,
                walls: [],
                openings: []
            )
        }

        // 4. Build closed perimeter walls; leave measuredLength = nil (null in JSON).
        let wallCount = vertices.count >= 3 ? vertices.count : 1
        var walls: [RoomWall] = []
        for i in 0..<wallCount {
            let vFrom = vertices[i]
            let vTo = vertices[(i + 1) % vertices.count]
            let wallThickness = nearestRawWallThickness(from: vFrom, to: vTo, rawWalls: alignedWalls)
            walls.append(
                RoomWall(
                    id: "w\(i)",
                    from: vFrom.id,
                    to: vTo.id,
                    thickness: wallThickness,
                    measuredLength: nil,
                    zeroEnd: "from"
                )
            )
        }

        // Map raw RoomPlan wall UUIDs to our ordered perimeter wall IDs for opening projection.
        var rawWallToWallId: [UUID: String] = [:]
        for rw in alignedWalls {
            let mid = Point2D(x: (rw.start.x + rw.end.x) / 2.0, y: (rw.start.y + rw.end.y) / 2.0)
            if let bestWallId = nearestWallId(for: mid, walls: walls, vertices: vertices) {
                rawWallToWallId[rw.id] = bestWallId
            }
        }

        // 5. Project doors/windows onto ordered walls; leave sill & height = nil (null in JSON).
        let vMap = Dictionary(uniqueKeysWithValues: vertices.map { ($0.id, $0) })
        let wMap = Dictionary(uniqueKeysWithValues: walls.map { ($0.id, $0) })
        var openings: [RoomOpening] = []

        for (idx, op) in alignedOpenings.enumerated() {
            let targetWallId: String? = {
                if let pid = op.parentWallId, let mapped = rawWallToWallId[pid] {
                    return mapped
                }
                return nearestWallId(for: op.center, walls: walls, vertices: vertices)
            }()

            guard let wallId = targetWallId,
                  let w = wMap[wallId],
                  let v1 = vMap[w.from],
                  let v2 = vMap[w.to] else { continue }

            let dx = v2.x - v1.x
            let dy = v2.y - v1.y
            let wallLen = hypot(dx, dy)
            guard wallLen > 0.10 else { continue }

            let ux = dx / wallLen
            let uy = dy / wallLen
            let proj = (op.center.x - v1.x) * ux + (op.center.y - v1.y) * uy
            let startDist = max(0.0, min(wallLen, proj - op.halfWidth))
            let endDist = max(startDist, min(wallLen, proj + op.halfWidth))
            guard endDist - startDist >= 0.15 else { continue }

            openings.append(
                RoomOpening(
                    id: "op\(idx)",
                    wallId: wallId,
                    kind: op.kind,
                    startDist: round2(startDist),
                    endDist: round2(endDist),
                    swingSide: -1,
                    hingeAt: "start",
                    sill: nil,
                    height: nil
                )
            )
        }

        return SkarifimaRoom(
            name: name,
            clearHeight: nil,
            floorLevel: nil,
            notes: "Αρχικό σκαρίφημα LiDAR (RoomPlan) — διαστάσεις null (μη επιβεβαιωμένες).",
            vertices: vertices,
            walls: walls,
            openings: openings
        )
    }

    private static func nearestWallId(for point: Point2D, walls: [RoomWall], vertices: [RoomVertex]) -> String? {
        let vMap = Dictionary(uniqueKeysWithValues: vertices.map { ($0.id, $0) })
        var bestId: String?
        var bestDist = Double.greatestFiniteMagnitude
        for w in walls {
            guard let v1 = vMap[w.from], let v2 = vMap[w.to] else { continue }
            let d = pointToSegmentDistance(
                p: point,
                a: Point2D(x: v1.x, y: v1.y),
                b: Point2D(x: v2.x, y: v2.y)
            )
            if d < bestDist {
                bestDist = d
                bestId = w.id
            }
        }
        return bestId
    }

    private static func nearestRawWallThickness(from vFrom: RoomVertex, to vTo: RoomVertex, rawWalls: [RawWall]) -> Double {
        let mid = Point2D(x: (vFrom.x + vTo.x) / 2.0, y: (vFrom.y + vTo.y) / 2.0)
        var bestDist = Double.greatestFiniteMagnitude
        var bestThickness = 0.25
        for rw in rawWalls {
            let d = pointToSegmentDistance(p: mid, a: rw.start, b: rw.end)
            if d < bestDist {
                bestDist = d
                bestThickness = rw.thickness
            }
        }
        return bestThickness
    }

    private static func pointToSegmentDistance(p: Point2D, a: Point2D, b: Point2D) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 1e-8 { return p.distance(to: a) }
        let t = max(0.0, min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let proj = Point2D(x: a.x + t * dx, y: a.y + t * dy)
        return p.distance(to: proj)
    }

    private static func round2(_ value: Double) -> Double {
        (value * 100.0).rounded() / 100.0
    }
}
