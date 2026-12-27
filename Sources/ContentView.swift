import SwiftUI

struct ContentView: View {
    @StateObject private var store = ScanStore()
    @State private var showScanner = false
    @State private var showTapScanner = false
    @State private var showSettings = false
    @State private var selectedScan: ScanRecord?
    @State private var statusMessage: String?
    @State private var scanTitle = "Σκαρίφημα LiDAR"

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Main action area
                VStack(spacing: 12) {
                    TextField("Όνομα σκαριφήματος", text: $scanTitle)
                        .textFieldStyle(.roundedBorder)
                        .padding(.horizontal)

                    Button {
                        showScanner = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.fill")
                            Text("Σκάναρε (Αυτόματο RoomPlan)")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)

                    Button {
                        showTapScanner = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "scope")
                            Text("Σημείο-Σημείο (Tap-to-Corner)")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(.bordered)
                    .padding(.horizontal)

                    Text("Οι διαστάσεις LiDAR αποθηκεύονται ως null (μη μετρημένες) για επιβεβαίωση με Leica DISTO στο SKARIFIMA_APP.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .padding(.top, 8)

                // Saved scans list
                if store.scans.isEmpty {
                    Spacer()
                    ContentUnavailableView(
                        "Κανένα σκανάρισμα ακόμα",
                        systemImage: "viewfinder",
                        description: Text("Πάτησε «Σκάναρε» για να δημιουργήσεις το πρώτο αρχικό σκαρίφημα.")
                    )
                    Spacer()
                } else {
                    List {
                        Section("Αποθηκευμένα σκαριφήματα") {
                            ForEach(store.scans) { record in
                                Button {
                                    selectedScan = record
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(record.project.title)
                                                .font(.headline)
                                                .foregroundStyle(.primary)
                                            Text("\(record.wallCount) τοίχοι · \(record.doorCount) πόρτες · \(record.windowCount) παράθυρα")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text(record.createdAt, style: .date)
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .onDelete { offsets in
                                for idx in offsets {
                                    store.delete(store.scans[idx])
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("SKARIFIMA LiDAR")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .fullScreenCover(isPresented: $showScanner) {
                RoomScannerSheet(defaultTitle: scanTitle.trimmingCharacters(in: .whitespaces).isEmpty ? "Σκαρίφημα LiDAR" : scanTitle) { project in
                    do {
                        let record = try store.save(project: project)
                        selectedScan = record
                    } catch {
                        statusMessage = "Αποτυχία αποθήκευσης: \(error.localizedDescription)"
                    }
                }
            }
            .fullScreenCover(isPresented: $showTapScanner) {
                TapToCornerSheet(defaultTitle: scanTitle.trimmingCharacters(in: .whitespaces).isEmpty ? "Σκαρίφημα LiDAR" : scanTitle) { project in
                    do {
                        let record = try store.save(project: project)
                        selectedScan = record
                    } catch {
                        statusMessage = "Αποτυχία αποθήκευσης: \(error.localizedDescription)"
                    }
                }
            }
            .sheet(item: $selectedScan) { record in
                ScanDetailSheet(record: record, store: store)
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet(serverURL: $store.serverURL)
            }
            .alert("Ενημέρωση", isPresented: Binding(
                get: { statusMessage != nil },
                set: { if !$0 { statusMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(statusMessage ?? "")
            }
        }
    }
}

private struct ScanDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let record: ScanRecord
    @ObservedObject var store: ScanStore

    @State private var isUploading = false
    @State private var showQR = false
    @State private var feedbackMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let room = record.project.rooms.first {
                        FloorplanPreviewView(room: room)
                            .frame(height: 280)
                    }

                    HStack(spacing: 12) {
                        LegendPill(color: .primary.opacity(0.75), label: "Τοίχοι (πρόχειροι)")
                        LegendPill(color: .orange, label: "Πόρτες")
                        LegendPill(color: .cyan, label: "Παράθυρα")
                    }

                    GroupBox("Σύνοψη αρχείου") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Schema: `schemaVersion: \(record.project.schemaVersion)`")
                            Text("Τοίχοι: \(record.wallCount) · Πόρτες: \(record.doorCount) · Παράθυρα: \(record.windowCount)")
                            Text("Διαστάσεις: `null` (προς επιβεβαίωση με Leica DISTO)")
                        }
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(spacing: 10) {
                        Button {
                            showQR = true
                        } label: {
                            Label("QR για Tablet (εκτός γραφείου)", systemImage: "qrcode")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            Task {
                                isUploading = true
                                defer { isUploading = false }
                                do {
                                    feedbackMessage = try await store.uploadToServer(record)
                                } catch {
                                    feedbackMessage = error.localizedDescription
                                }
                            }
                        } label: {
                            HStack {
                                if isUploading {
                                    ProgressView()
                                } else {
                                    Image(systemName: "paperplane.fill")
                                }
                                Text("Στο SKARIFIMA (Server)")
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isUploading)

                        ShareLink(item: record.fileURL) {
                            Label("Εξαγωγή .json (Share)", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
            .navigationTitle(record.project.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Κλείσιμο") { dismiss() }
                }
            }
            .sheet(isPresented: $showQR) {
                QRCodeSheet(record: record)
            }
            .alert("Αποστολή", isPresented: Binding(
                get: { feedbackMessage != nil },
                set: { if !$0 { feedbackMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(feedbackMessage ?? "")
            }
        }
    }
}

private struct LegendPill: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.caption)
        }
    }
}

private struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var serverURL: String

    var body: some View {
        NavigationStack {
            Form {
                Section("Server SKARIFIMA_APP (προαιρετικό)") {
                    TextField("π.χ. http://192.168.1.134:8770", text: $serverURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }
                Section {
                    Text("Αν αφήσεις το πεδίο κενό, η εφαρμογή δουλεύει πλήρως αυτόνομα και μπορείς να εξάγεις τα αρχεία .json μέσω Share (iCloud / Google Drive / AirDrop).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Ρυθμίσεις")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Έτοιμο") { dismiss() }
                }
            }
        }
    }
}
