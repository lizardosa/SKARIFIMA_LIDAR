import SwiftUI
import Combine
import ARKit
import SceneKit
import UIKit
import simd

/// Manual LiDAR Tap-to-Corner scanner for skewed/old stone buildings where
/// automatic RoomPlan tends to force 90-degree walls.
///
/// Includes independent live ON/OFF toggles:
/// - Filter (median of multiple raycast samples vs instant single tap)
/// - 90° Snap (OFF by default so real skewed angles are preserved)
/// - Loop Closure Δ indicator (purely informational, never alters vertices)
/// - Separate "Τομή" mode: 2 points on Wall A + 2 points on Wall B -> exact
///   2D mathematical intersection (useful when a corner is hidden behind furniture)
///
/// All exported measurements remain explicitly `null` in SKARIFIMA_APP schemaVersion: 2.
struct TapToCornerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let defaultTitle: String
    let onFinish: (SkarifimaProject) -> Void

    @StateObject private var model = TapToCornerModel()
    @State private var arController = TapARController()

    var body: some View {
        ZStack {
            if ARWorldTrackingConfiguration.isSupported {
                TapARViewContainer(controller: arController, onFrameTick: {
                    if model.showClosureDelta && model.corners.count >= 2 {
                        model.liveClosureDelta = arController.measureClosureDelta(to: model.corners[0].world)
                    } else {
                        model.liveClosureDelta = nil
                    }
                })
                .ignoresSafeArea()

                // Center crosshair
                CrosshairOverlay(mode: model.activeMode)
                    .allowsHitTesting(false)

                VStack(spacing: 10) {
                    // Top bar: Cancel + live minimap + Done
                    HStack(alignment: .top) {
                        Button {
                            dismiss()
                        } label: {
                            Label("Ακύρωση", systemImage: "xmark")
                                .font(.subheadline.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.ultraThinMaterial, in: Capsule())
                        }

                        Spacer()

                        if !model.corners.isEmpty {
                            TapMinimapView(
                                corners: model.corners.map(\.pt2D),
                                openings: model.openings,
                                pendingStart: model.pendingOpeningStart?.pt2D
                            )
                            .frame(width: 112, height: 112)
                            .padding(6)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }

                        Spacer()

                        Button {
                            if let project = model.buildProject(title: defaultTitle) {
                                onFinish(project)
                                dismiss()
                            } else {
                                model.statusText = "Πρόσθεσε τουλάχιστον 2 κορυφές πριν το «Τέλος»."
                            }
                        } label: {
                            Label("Τέλος", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(model.corners.count >= 2 ? Color.green : Color.gray, in: Capsule())
                        }
                        .disabled(model.corners.count < 2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 8)

                    // Independent ON/OFF toggles
                    HStack(spacing: 8) {
                        ToggleChip(title: "Φίλτρο", isOn: $model.useMedianFilter)
                        ToggleChip(title: "90° Snap", isOn: $model.useOrthoSnap)
                        ToggleChip(title: "Δ κλεισ.", isOn: $model.showClosureDelta)
                    }

                    // Informational closure delta readout
                    if let delta = model.liveClosureDelta {
                        let cm = Int((delta * 100.0).rounded())
                        Text("Δ από 1η κορυφή: \(cm) cm")
                            .font(.caption.bold())
                            .foregroundStyle(delta < 0.05 ? .green : (delta < 0.15 ? .yellow : .orange))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.65), in: Capsule())
                    }

                    Spacer()

                    // Status / guidance banner
                    Text(model.statusText)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.65), in: Capsule())
                        .padding(.horizontal, 12)

                    // Primary capture action button
                    Button {
                        triggerCapture()
                    } label: {
                        HStack(spacing: 8) {
                            if model.isSampling {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: model.primaryActionIcon)
                            }
                            Text(model.primaryActionTitle)
                                .font(.headline)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(model.primaryActionColor, in: Capsule())
                    }
                    .disabled(model.isSampling)
                    .padding(.horizontal, 20)

                    // Mode selector + Undo
                    HStack(spacing: 8) {
                        ModeChip(title: "Κορυφή", icon: "scope", active: model.activeMode == .corner) {
                            model.setMode(.corner)
                        }
                        ModeChip(title: "Τομή", icon: "angle", active: model.activeMode == .intersection) {
                            model.setMode(.intersection)
                        }
                        ModeChip(title: "Πόρτα", icon: "door.left.hand.open", active: model.activeMode == .door) {
                            model.setMode(.door)
                        }
                        ModeChip(title: "Παράθ.", icon: "window.vertical.open", active: model.activeMode == .window) {
                            model.setMode(.window)
                        }
                        Button {
                            model.undo()
                            arController.syncMarkers(model: model)
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .disabled(!model.canUndo)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 18)
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "viewfinder.circle")
                        .font(.system(size: 52))
                        .foregroundStyle(.secondary)
                    Text("Δεν υποστηρίζεται ARKit")
                        .font(.title2.bold())
                    Text("Η λειτουργία Σημείο-Σημείο απαιτεί iPhone/iPad με ARKit και LiDAR.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                    Button("Κλείσιμο") { dismiss() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func triggerCapture() {
        model.isSampling = true
        let sampleCount = model.useMedianFilter ? 9 : 1
        arController.sampleCenterPoint(samples: sampleCount) { result in
            model.isSampling = false
            guard let worldPt = result else {
                model.statusText = "Δεν βρέθηκε επιφάνεια LiDAR — πλησίασε λίγο ή στρέψε στον τοίχο."
                return
            }
            model.handleCapturedPoint(worldPt)
            arController.syncMarkers(model: model)
        }
    }
}

// MARK: - Model & Geometry

private enum TapCaptureMode: Equatable {
    case corner
    case intersection
    case door
    case window
}

private struct TapPoint {
    let world: SIMD3<Float>

    /// Top-down floorplan projection: X -> +X, -Z -> +Y.
    var pt2D: CGPoint {
        CGPoint(x: Double(world.x), y: Double(-world.z))
    }
}

private struct TapOpening {
    let kind: String // "door" | "window"
    let start: TapPoint
    let end: TapPoint
}

@MainActor
private final class TapToCornerModel: ObservableObject {
    @Published var corners: [TapPoint] = []
    @Published var openings: [TapOpening] = []
    @Published var intersectionSamples: [TapPoint] = []
    @Published var pendingOpeningStart: TapPoint?

    @Published var activeMode: TapCaptureMode = .corner
    @Published var useMedianFilter: Bool = true
    @Published var useOrthoSnap: Bool = false
    @Published var showClosureDelta: Bool = true

    @Published var isSampling: Bool = false
    @Published var liveClosureDelta: Double?
    @Published var statusText: String = "Σημάδεψε την 1η γωνία και πάτα «Κορυφή»."

    private var history: [HistoryAction] = []
    private enum HistoryAction {
        case corner
        case opening
    }

    var canUndo: Bool {
        !intersectionSamples.isEmpty || pendingOpeningStart != nil || !history.isEmpty
    }

    var primaryActionTitle: String {
        switch activeMode {
        case .corner:
            return "Κορυφή #\(corners.count + 1)"
        case .intersection:
            return "Σημείο Τομής (\(intersectionSamples.count + 1)/4)"
        case .door:
            return pendingOpeningStart == nil ? "Αρχή Πόρτας" : "Τέλος Πόρτας"
        case .window:
            return pendingOpeningStart == nil ? "Αρχή Παραθύρου" : "Τέλος Παραθύρου"
        }
    }

    var primaryActionIcon: String {
        switch activeMode {
        case .corner: return "plus.circle.fill"
        case .intersection: return "angle"
        case .door: return "door.left.hand.open"
        case .window: return "window.vertical.open"
        }
    }

    var primaryActionColor: Color {
        switch activeMode {
        case .corner: return .accentColor
        case .intersection: return .purple
        case .door: return .orange
        case .window: return .cyan
        }
    }

    func setMode(_ mode: TapCaptureMode) {
        activeMode = mode
        intersectionSamples = []
        pendingOpeningStart = nil
        switch mode {
        case .corner:
            statusText = "Σημάδεψε τη γωνία και πάτα «Κορυφή #\(corners.count + 1)»."
        case .intersection:
            statusText = "Τομή: πάρε 2 καθαρά σημεία στον 1ο τοίχο (1–2/4) και 2 στον 2ο (3–4/4)."
        case .door:
            statusText = "Πόρτα: σημάδεψε την 1η λαμπά (αρχή)."
        case .window:
            statusText = "Παράθυρο: σημάδεψε την 1η λαμπά (αρχή)."
        }
    }

    func handleCapturedPoint(_ rawWorld: SIMD3<Float>) {
        switch activeMode {
        case .corner:
            let finalWorld = useOrthoSnap ? snapOrtho(rawWorld) : rawWorld
            corners.append(TapPoint(world: finalWorld))
            history.append(.corner)
            statusText = "Αποθηκεύτηκε κορυφή #\(corners.count). Συνέχισε στην επόμενη ή πάτα «Τέλος»."

        case .intersection:
            intersectionSamples.append(TapPoint(world: rawWorld))
            let c = intersectionSamples.count
            if c == 1 {
                statusText = "1/4 ΟΚ — πάρε 2ο σημείο στον ΙΔΙΟ 1ο τοίχο."
            } else if c == 2 {
                statusText = "2/4 ΟΚ (1ος τοίχος έτοιμος) — πάρε 1ο σημείο στον 2ο τοίχο."
            } else if c == 3 {
                statusText = "3/4 ΟΚ — πάρε 2ο σημείο στον ΙΔΙΟ 2ο τοίχο."
            } else if c >= 4 {
                let p1 = intersectionSamples[0].world
                let p2 = intersectionSamples[1].world
                let p3 = intersectionSamples[2].world
                let p4 = intersectionSamples[3].world
                intersectionSamples = []
                if let hit = intersectLines2D(p1, p2, p3, p4) {
                    let finalWorld = useOrthoSnap ? snapOrtho(hit) : hit
                    corners.append(TapPoint(world: finalWorld))
                    history.append(.corner)
                    statusText = "Υπολογίστηκε κρυμμένη κορυφή #\(corners.count) από τομή τοίχων!"
                    activeMode = .corner
                } else {
                    statusText = "Οι 2 τοίχοι βγήκαν σχεδόν παράλληλοι — ξαναπάρε 4 σημεία."
                }
            }

        case .door, .window:
            let kind = activeMode == .door ? "door" : "window"
            let label = activeMode == .door ? "Πόρτα" : "Παράθυρο"
            if let start = pendingOpeningStart {
                let end = TapPoint(world: rawWorld)
                pendingOpeningStart = nil
                let dist = hypot(end.pt2D.x - start.pt2D.x, end.pt2D.y - start.pt2D.y)
                if dist >= 0.15 {
                    openings.append(TapOpening(kind: kind, start: start, end: end))
                    history.append(.opening)
                    statusText = "Καταχωρήθηκε \(label). Μπορείς να βάλεις κι άλλο ή να γυρίσεις σε «Κορυφή»."
                } else {
                    statusText = "Πολύ μικρό άνοιγμα — ξαναδοκίμασε."
                }
            } else {
                pendingOpeningStart = TapPoint(world: rawWorld)
                statusText = "\(label): σημάδεψε τώρα τη 2η λαμπά (τέλος)."
            }
        }
    }

    func undo() {
        if !intersectionSamples.isEmpty {
            intersectionSamples.removeLast()
            statusText = "Αφαιρέθηκε σημείο τομής."
            return
        }
        if pendingOpeningStart != nil {
            pendingOpeningStart = nil
            statusText = "Ακυρώθηκε η αρχή ανοίγματος."
            return
        }
        guard let last = history.popLast() else { return }
        switch last {
        case .corner:
            if !corners.isEmpty { corners.removeLast() }
            statusText = "Αφαιρέθηκε η τελευταία κορυφή."
        case .opening:
            if !openings.isEmpty { openings.removeLast() }
            statusText = "Αφαιρέθηκε το τελευταίο άνοιγμα."
        }
    }

    /// Snaps new segment to nearest 90-degree angle relative to the first wall (or world axes).
    private func snapOrtho(_ world: SIMD3<Float>) -> SIMD3<Float> {
        guard let prev = corners.last?.world else { return world }
        let baseAngle: Float
        if corners.count >= 2 {
            let a = corners[0].world
            let b = corners[1].world
            baseAngle = atan2(-(b.z - a.z), b.x - a.x)
        } else {
            baseAngle = 0
        }
        let dx = world.x - prev.x
        let dy = -(world.z - prev.z)
        let len = hypot(dx, dy)
        guard len > 0.05 else { return world }

        let rel = atan2(dy, dx) - baseAngle
        let snappedRel = (rel / (Float.pi / 2.0)).rounded() * (Float.pi / 2.0)
        let finalAngle = baseAngle + snappedRel
        return SIMD3<Float>(
            prev.x + cos(finalAngle) * len,
            world.y,
            prev.z - sin(finalAngle) * len
        )
    }

    /// Exact 2D line–line intersection in floorplan plane (X, -Z).
    private func intersectLines2D(
        _ a1: SIMD3<Float>, _ a2: SIMD3<Float>,
        _ b1: SIMD3<Float>, _ b2: SIMD3<Float>
    ) -> SIMD3<Float>? {
        let x1 = Double(a1.x), y1 = Double(-a1.z)
        let x2 = Double(a2.x), y2 = Double(-a2.z)
        let x3 = Double(b1.x), y3 = Double(-b1.z)
        let x4 = Double(b2.x), y4 = Double(-b2.z)

        let denom = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)
        guard abs(denom) > 1e-3 else { return nil }

        let t = ((x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4)) / denom
        let ix = x1 + t * (x2 - x1)
        let iy = y1 + t * (y2 - y1)
        let avgY = (a1.y + a2.y + b1.y + b2.y) / 4.0

        // Reject wild intersections (> 30m away from sample centroid).
        let cx = (x1 + x2 + x3 + x4) / 4.0
        let cy = (y1 + y2 + y3 + y4) / 4.0
        guard hypot(ix - cx, iy - cy) < 30.0 else { return nil }

        return SIMD3<Float>(Float(ix), avgY, Float(-iy))
    }

    /// Builds a SKARIFIMA_APP schemaVersion: 2 project preserving the EXACT user-tapped
    /// vertex order (important for L/U-shaped concave rooms), auto-rotating the longest
    /// wall horizontally, and forcing all measured fields to explicit JSON `null`.
    func buildProject(title: String) -> SkarifimaProject? {
        guard corners.count >= 2 else { return nil }

        let rawPts = corners.map { (x: Double($0.world.x), y: Double(-$0.world.z)) }
        let segCount = rawPts.count >= 3 ? rawPts.count : 1

        // Auto-align longest tapped wall horizontally.
        var bestLen = -1.0
        var rotAngle = 0.0
        for i in 0..<segCount {
            let a = rawPts[i]
            let b = rawPts[(i + 1) % rawPts.count]
            let l = hypot(b.x - a.x, b.y - a.y)
            if l > bestLen {
                bestLen = l
                rotAngle = atan2(b.y - a.y, b.x - a.x)
            }
        }
        let cosA = cos(-rotAngle)
        let sinA = sin(-rotAngle)
        func rotate(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            (x * cosA - y * sinA, x * sinA + y * cosA)
        }

        let rotated = rawPts.map { rotate($0.x, $0.y) }
        let minX = rotated.map(\.x).min() ?? 0.0
        let minY = rotated.map(\.y).min() ?? 0.0
        func align(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            let r = rotate(x, y)
            return (r.x - minX, r.y - minY)
        }

        let vertices = rotated.enumerated().map { idx, pt in
            RoomVertex(id: "v\(idx)", x: round2(pt.x - minX), y: round2(pt.y - minY))
        }

        var walls: [RoomWall] = []
        for i in 0..<segCount {
            walls.append(
                RoomWall(
                    id: "w\(i)",
                    from: vertices[i].id,
                    to: vertices[(i + 1) % vertices.count].id,
                    thickness: 0.25,
                    measuredLength: nil,
                    zeroEnd: "from"
                )
            )
        }

        // Project user-tapped openings onto nearest perimeter wall.
        let vMap = Dictionary(uniqueKeysWithValues: vertices.map { ($0.id, $0) })
        var roomOpenings: [RoomOpening] = []
        for (idx, op) in openings.enumerated() {
            let a = align(Double(op.start.world.x), Double(-op.start.world.z))
            let b = align(Double(op.end.world.x), Double(-op.end.world.z))
            let mid = (x: (a.x + b.x) / 2.0, y: (a.y + b.y) / 2.0)

            var bestWall: RoomWall?
            var bestDist = Double.greatestFiniteMagnitude
            for w in walls {
                guard let v1 = vMap[w.from], let v2 = vMap[w.to] else { continue }
                let d = distPointToSeg(px: mid.x, py: mid.y, ax: v1.x, ay: v1.y, bx: v2.x, by: v2.y)
                if d < bestDist {
                    bestDist = d
                    bestWall = w
                }
            }
            guard let w = bestWall, let v1 = vMap[w.from], let v2 = vMap[w.to] else { continue }
            let dx = v2.x - v1.x
            let dy = v2.y - v1.y
            let len = hypot(dx, dy)
            guard len > 0.10 else { continue }
            let ux = dx / len
            let uy = dy / len
            let tA = max(0.0, min(len, (a.x - v1.x) * ux + (a.y - v1.y) * uy))
            let tB = max(0.0, min(len, (b.x - v1.x) * ux + (b.y - v1.y) * uy))
            let startDist = min(tA, tB)
            let endDist = max(tA, tB)
            guard endDist - startDist >= 0.15 else { continue }

            roomOpenings.append(
                RoomOpening(
                    id: "op\(idx)",
                    wallId: w.id,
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

        let room = SkarifimaRoom(
            name: "Χώρος 1",
            clearHeight: nil,
            floorLevel: nil,
            notes: "Αρχικό σκαρίφημα LiDAR Σημείο-Σημείο (Tap-to-Corner) — διαστάσεις null (μη επιβεβαιωμένες).",
            vertices: vertices,
            walls: walls,
            openings: roomOpenings
        )
        return SkarifimaProject(title: title, location: "Μήλος", rooms: [room])
    }

    private func distPointToSeg(px: Double, py: Double, ax: Double, ay: Double, bx: Double, by: Double) -> Double {
        let dx = bx - ax
        let dy = by - ay
        let lenSq = dx * dx + dy * dy
        if lenSq < 1e-8 { return hypot(px - ax, py - ay) }
        let t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / lenSq))
        return hypot(px - (ax + t * dx), py - (ay + t * dy))
    }

    private func round2(_ value: Double) -> Double {
        (value * 100.0).rounded() / 100.0
    }
}

// MARK: - ARKit Controller

@MainActor
final class TapARController {
    weak var sceneView: ARSCNView?
    private let markerRoot = SCNNode()

    func attach(to view: ARSCNView) {
        sceneView = view
        if markerRoot.parent == nil {
            view.scene.rootNode.addChildNode(markerRoot)
        }
    }

    func singleCenterRaycast() -> SIMD3<Float>? {
        guard let view = sceneView else { return nil }
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let targets: [ARRaycastQuery.Target] = [.existingPlaneGeometry, .estimatedPlane]
        for target in targets {
            if let query = view.raycastQuery(from: center, allowing: target, alignment: .any),
               let hit = view.session.raycast(query).first {
                let c = hit.worldTransform.columns.3
                return SIMD3<Float>(c.x, c.y, c.z)
            }
        }
        return nil
    }

    func sampleCenterPoint(samples: Int, completion: @escaping (SIMD3<Float>?) -> Void) {
        if samples <= 1 {
            completion(singleCenterRaycast())
            return
        }
        var collected: [SIMD3<Float>] = []
        var taken = 0
        func step() {
            if let pt = self.singleCenterRaycast() {
                collected.append(pt)
            }
            taken += 1
            if taken >= samples {
                guard !collected.isEmpty else {
                    completion(nil)
                    return
                }
                let xs = collected.map(\.x).sorted()
                let ys = collected.map(\.y).sorted()
                let zs = collected.map(\.z).sorted()
                let mid = collected.count / 2
                completion(SIMD3<Float>(xs[mid], ys[mid], zs[mid]))
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                    step()
                }
            }
        }
        step()
    }

    func measureClosureDelta(to firstCorner: SIMD3<Float>) -> Double? {
        guard let pt = singleCenterRaycast() else { return nil }
        return Double(hypot(pt.x - firstCorner.x, pt.z - firstCorner.z))
    }

    func syncMarkers(model: TapToCornerModel) {
        markerRoot.childNodes.forEach { $0.removeFromParentNode() }

        // Corners (first corner green, others yellow)
        for (idx, c) in model.corners.enumerated() {
            let color: UIColor = idx == 0 ? .systemGreen : .systemYellow
            markerRoot.addChildNode(makeSphere(at: c.world, radius: 0.03, color: color))
            if idx > 0 {
                markerRoot.addChildNode(makeLine(from: model.corners[idx - 1].world, to: c.world, color: .white))
            }
        }
        if model.corners.count >= 3 {
            markerRoot.addChildNode(makeLine(from: model.corners.last!.world, to: model.corners[0].world, color: UIColor.white.withAlphaComponent(0.45)))
        }

        // Pending intersection wall samples (purple)
        for s in model.intersectionSamples {
            markerRoot.addChildNode(makeSphere(at: s.world, radius: 0.025, color: .systemPurple))
        }
        if model.intersectionSamples.count >= 2 {
            markerRoot.addChildNode(makeLine(from: model.intersectionSamples[0].world, to: model.intersectionSamples[1].world, color: .systemPurple))
        }
        if model.intersectionSamples.count >= 4 {
            markerRoot.addChildNode(makeLine(from: model.intersectionSamples[2].world, to: model.intersectionSamples[3].world, color: .systemPurple))
        }

        // Openings (doors orange, windows cyan)
        for op in model.openings {
            let color: UIColor = op.kind == "window" ? .systemCyan : .systemOrange
            markerRoot.addChildNode(makeLine(from: op.start.world, to: op.end.world, color: color))
        }
        if let pending = model.pendingOpeningStart {
            let color: UIColor = model.activeMode == .window ? .systemCyan : .systemOrange
            markerRoot.addChildNode(makeSphere(at: pending.world, radius: 0.025, color: color))
        }
    }

    private func makeSphere(at pos: SIMD3<Float>, radius: CGFloat, color: UIColor) -> SCNNode {
        let geom = SCNSphere(radius: radius)
        geom.firstMaterial?.diffuse.contents = color
        let node = SCNNode(geometry: geom)
        node.position = SCNVector3(pos.x, pos.y, pos.z)
        return node
    }

    private func makeLine(from a: SIMD3<Float>, to b: SIMD3<Float>, color: UIColor) -> SCNNode {
        let diff = b - a
        let len = simd_length(diff)
        guard len > 0.005 else { return SCNNode() }
        let cyl = SCNCylinder(radius: 0.008, height: CGFloat(len))
        cyl.firstMaterial?.diffuse.contents = color
        let node = SCNNode(geometry: cyl)
        node.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
        node.look(at: SCNVector3(b.x, b.y, b.z), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
        return node
    }
}

private struct TapARViewContainer: UIViewRepresentable {
    let controller: TapARController
    let onFrameTick: () -> Void

    func makeCoordinator() -> TapARCoordinator {
        TapARCoordinator(onFrameTick: onFrameTick)
    }

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.autoenablesDefaultLighting = true
        view.session.delegate = context.coordinator

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.vertical, .horizontal]
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
        }
        config.environmentTexturing = .none
        view.session.run(config, options: [.resetTracking, .removeExistingAnchors])

        controller.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {}

    static func dismantleUIView(_ uiView: ARSCNView, coordinator: TapARCoordinator) {
        uiView.session.pause()
    }
}

@objc(TapARCoordinator)
final class TapARCoordinator: NSObject, ARSessionDelegate {
    private let onFrameTick: () -> Void
    private var lastTick: TimeInterval = 0

    init(onFrameTick: @escaping () -> Void) {
        self.onFrameTick = onFrameTick
        super.init()
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        if frame.timestamp - lastTick >= 0.25 {
            lastTick = frame.timestamp
            DispatchQueue.main.async {
                self.onFrameTick()
            }
        }
    }
}

// MARK: - Small UI Helpers

private struct CrosshairOverlay: View {
    let mode: TapCaptureMode

    private var color: Color {
        switch mode {
        case .corner: return .yellow
        case .intersection: return .purple
        case .door: return .orange
        case .window: return .cyan
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color, lineWidth: 2)
                .frame(width: 28, height: 28)
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
        }
    }
}

private struct ToggleChip: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Text("\(title): \(isOn ? "ON" : "OFF")")
                .font(.caption2.bold())
                .foregroundStyle(isOn ? .black : .white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isOn ? Color.white.opacity(0.9) : Color.black.opacity(0.55), in: Capsule())
        }
    }
}

private struct ModeChip: View {
    let title: String
    let icon: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.subheadline)
                Text(title)
                    .font(.caption2.bold())
            }
            .foregroundStyle(active ? .black : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? Color.white : Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct TapMinimapView: View {
    let corners: [CGPoint]
    let openings: [TapOpening]
    let pendingStart: CGPoint?

    var body: some View {
        Canvas { context, size in
            var allPts = corners
            if let p = pendingStart { allPts.append(p) }
            guard !allPts.isEmpty else { return }

            let xs = allPts.map(\.x)
            let ys = allPts.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(),
                  let minY = ys.min(), let maxY = ys.max() else { return }

            let spanX = max(CGFloat(0.5), maxX - minX)
            let spanY = max(CGFloat(0.5), maxY - minY)
            let pad: CGFloat = 10
            let scale = min((size.width - pad * 2) / spanX, (size.height - pad * 2) / spanY)
            let offX = (size.width - spanX * scale) / 2
            let offY = (size.height - spanY * scale) / 2

            func map(_ pt: CGPoint) -> CGPoint {
                CGPoint(
                    x: offX + (pt.x - minX) * scale,
                    y: size.height - (offY + (pt.y - minY) * scale)
                )
            }

            // Walls
            if corners.count >= 2 {
                var path = Path()
                path.move(to: map(corners[0]))
                for i in 1..<corners.count {
                    path.addLine(to: map(corners[i]))
                }
                if corners.count >= 3 {
                    path.closeSubpath()
                }
                context.stroke(path, with: .color(.primary.opacity(0.85)), lineWidth: 2)
            }

            // Openings
            for op in openings {
                var p = Path()
                p.move(to: map(op.start.pt2D))
                p.addLine(to: map(op.end.pt2D))
                context.stroke(p, with: .color(op.kind == "window" ? .cyan : .orange), lineWidth: 4)
            }

            // Corner dots
            for (i, c) in corners.enumerated() {
                let p = map(c)
                let rect = CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)
                context.fill(Path(ellipseIn: rect), with: .color(i == 0 ? .green : .yellow))
            }
        }
    }
}
