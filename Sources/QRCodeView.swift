import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

/// Builds a compact URL fragment for direct offline iPhone -> Tablet transfer via QR code:
/// https://statuesque-daffodil-391b67.netlify.app/#lidar=<base64url>
///
/// Format inside base64url JSON:
/// { "v": 1, "t": "<title>", "p": [[x,y], ...], "o": [[wallIdx, "d"|"w", start, end], ...] }
/// Note: all measured dimensions remain null when imported into SKARIFIMA_APP.
enum LidarQRCodec {
    static let baseURL = "https://statuesque-daffodil-391b67.netlify.app/#lidar="
    static let maxRecommendedURLLength = 1800

    static func encodeURL(project: SkarifimaProject) -> String? {
        guard let room = project.rooms.first, !room.vertices.isEmpty else { return nil }

        let vIndexById = Dictionary(uniqueKeysWithValues: room.vertices.enumerated().map { ($0.element.id, $0.offset) })
        let wallIndexById = Dictionary(uniqueKeysWithValues: room.walls.enumerated().map { ($0.element.id, $0.offset) })

        let points: [[Double]] = room.vertices.map { [round2($0.x), round2($0.y)] }
        var openings: [[Any]] = []
        for op in room.openings {
            guard let wIdx = wallIndexById[op.wallId] else { continue }
            let kindCode = op.kind == "window" ? "w" : "d"
            openings.append([wIdx, kindCode, round2(op.startDist), round2(op.endDist)])
        }

        // Preserve wall order only if walls aren't standard cyclic pairs.
        var payload: [String: Any] = [
            "v": 1,
            "t": project.title,
            "p": points,
            "o": openings
        ]
        // Optional sanity check: all walls match (i -> (i+1)%n).
        let isCyclic = room.walls.enumerated().allSatisfy { idx, w in
            let fromIdx = vIndexById[w.from]
            let toIdx = vIndexById[w.to]
            return fromIdx == idx && toIdx == ((idx + 1) % room.vertices.count)
        }
        if !isCyclic {
            payload["w"] = room.walls.compactMap { w -> [Int]? in
                guard let f = vIndexById[w.from], let t = vIndexById[w.to] else { return nil }
                return [f, t]
            }
        }

        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            return nil
        }

        let b64 = jsonData.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")

        return baseURL + b64
    }

    static func generateQRImage(from text: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    private static func round2(_ value: Double) -> Double {
        (value * 100.0).rounded() / 100.0
    }
}

struct QRCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let record: ScanRecord

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let urlString = LidarQRCodec.encodeURL(project: record.project) {
                    if urlString.count > LidarQRCodec.maxRecommendedURLLength {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 48))
                            .foregroundStyle(.orange)
                        Text("Πολύ μεγάλο σκαρίφημα για 1 QR")
                            .font(.headline)
                        Text("Μέγεθος: \(urlString.count) χαρακτήρες (όριο \(LidarQRCodec.maxRecommendedURLLength)). Χρησιμοποίησε «Εξαγωγή .json (Share)» (π.χ. Google Drive ή LocalSend) και άνοιξέ το στο tablet.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    } else if let qrImage = LidarQRCodec.generateQRImage(from: urlString) {
                        Text("Σκάναρε με την κάμερα του Tablet")
                            .font(.headline)

                        Image(uiImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 300, maxHeight: 300)
                            .padding(16)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .shadow(radius: 4)

                        Text("\(record.wallCount) τοίχοι · \(record.doorCount) πόρτες · \(record.windowCount) παράθυρα")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Text("Μέγεθος QR: \(urlString.count) χαρ. · Διαστάσεις: null")
                            .font(.caption)
                            .foregroundStyle(.tertiary)

                        Text("Ανοίγει κατευθείαν το SKARIFIMA_APP (με πλήρη διατήρηση Bluetooth & Server).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    } else {
                        Text("Αποτυχία δημιουργίας QR.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Δεν υπάρχουν κορυφές για δημιουργία QR.")
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding()
            .navigationTitle("QR για Tablet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Κλείσιμο") { dismiss() }
                }
            }
        }
    }
}
