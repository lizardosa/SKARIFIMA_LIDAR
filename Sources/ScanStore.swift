import Foundation
import Combine

@MainActor
final class ScanStore: ObservableObject {
    @Published var scans: [ScanRecord] = []
    @Published var serverURL: String {
        didSet {
            UserDefaults.standard.set(serverURL, forKey: "skarifima_server_url")
        }
    }

    private let scansDir: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.scansDir = docs.appendingPathComponent("Scans", isDirectory: true)
        self.serverURL = UserDefaults.standard.string(forKey: "skarifima_server_url") ?? ""
        try? FileManager.default.createDirectory(at: scansDir, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: scansDir,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            scans = []
            return
        }

        let decoder = JSONDecoder()
        var loaded: [ScanRecord] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let project = try? decoder.decode(SkarifimaProject.self, from: data) else {
                continue
            }
            let values = try? url.resourceValues(forKeys: [.creationDateKey])
            let created = values?.creationDate ?? Date()
            loaded.append(
                ScanRecord(
                    id: project.projectId,
                    fileURL: url,
                    project: project,
                    createdAt: created
                )
            )
        }
        scans = loaded.sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    func save(project: SkarifimaProject) throws -> ScanRecord {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(project)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: Date())
        let safeTitle = project.title
            .replacingOccurrences(of: " ", with: "_")
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-")).inverted)
            .joined()
        let baseName = safeTitle.isEmpty ? "LiDAR" : safeTitle
        let url = scansDir.appendingPathComponent("\(baseName)_\(stamp).json")

        try data.write(to: url, options: .atomic)
        let record = ScanRecord(id: project.projectId, fileURL: url, project: project, createdAt: Date())
        scans.insert(record, at: 0)
        return record
    }

    func delete(_ record: ScanRecord) {
        try? FileManager.default.removeItem(at: record.fileURL)
        scans.removeAll { $0.id == record.id }
    }

    func uploadToServer(_ record: ScanRecord) async throws -> String {
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw UploadError.missingURL
        }
        let normalized = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        guard let url = URL(string: "\(normalized)/api/import_lidar") else {
            throw UploadError.invalidURL
        }

        let data = try Data(contentsOf: record.fileURL)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = data

        let (respData, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw UploadError.badResponse("Άγνωστη απάντηση από server.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let bodyText = String(data: respData, encoding: .utf8) ?? ""
            throw UploadError.badResponse("HTTP \(http.statusCode) \(bodyText)")
        }
        return "Στάλθηκε στον server SKARIFIMA_APP."
    }

    enum UploadError: LocalizedError {
        case missingURL
        case invalidURL
        case badResponse(String)

        var errorDescription: String? {
            switch self {
            case .missingURL:
                return "Δεν έχει οριστεί διεύθυνση server στις Ρυθμίσεις (π.χ. http://192.168.1.134:8770). Μπορείς να εξάγεις το αρχείο .json μέσω Share."
            case .invalidURL:
                return "Μη έγκυρη διεύθυνση server."
            case .badResponse(let msg):
                return "Αποτυχία αποστολής: \(msg)"
            }
        }
    }
}
