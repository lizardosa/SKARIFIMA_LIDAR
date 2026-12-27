import SwiftUI
import RoomPlan

struct RoomScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let defaultTitle: String
    let onFinish: (SkarifimaProject) -> Void

    @State private var shouldStop = false
    @State private var isProcessing = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            if RoomCaptureSession.isSupported {
                RoomCaptureContainerView(
                    shouldStop: $shouldStop,
                    onResult: { capturedRoom in
                        let project = RoomPlanConverter.convert(
                            capturedRoom: capturedRoom,
                            title: defaultTitle
                        )
                        onFinish(project)
                        dismiss()
                    },
                    onError: { err in
                        isProcessing = false
                        errorMessage = err.localizedDescription
                    }
                )
                .ignoresSafeArea()

                VStack {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Label("Ακύρωση", systemImage: "xmark")
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        Spacer()
                    }
                    .padding()

                    Spacer()

                    if isProcessing {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Επεξεργασία σκαναρίσματος…")
                                .font(.headline)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 30)
                    } else {
                        Button {
                            isProcessing = true
                            shouldStop = true
                        } label: {
                            Label("Τέλος σκαναρίσματος", systemImage: "checkmark.circle.fill")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 14)
                                .background(Color.accentColor, in: Capsule())
                        }
                        .padding(.bottom, 30)
                    }
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "viewfinder.circle")
                        .font(.system(size: 52))
                        .foregroundStyle(.secondary)
                    Text("Δεν διατίθεται LiDAR")
                        .font(.title2.bold())
                    Text("Η σάρωση χώρου απαιτεί φυσική συσκευή iPhone/iPad Pro με αισθητήρα LiDAR και iOS 17+.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                    Button("Κλείσιμο") {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .alert("Σφάλμα σκαναρίσματος", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { dismiss() }
        } message: {
            Text(errorMessage ?? "")
        }
    }
}

private struct RoomCaptureContainerView: UIViewRepresentable {
    @Binding var shouldStop: Bool
    let onResult: (CapturedRoom) -> Void
    let onError: (Error) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onResult: onResult, onError: onError)
    }

    func makeUIView(context: Context) -> RoomCaptureView {
        let captureView = RoomCaptureView(frame: .zero)
        captureView.delegate = context.coordinator
        context.coordinator.captureView = captureView

        let config = RoomCaptureSession.Configuration()
        captureView.captureSession.run(configuration: config)
        return captureView
    }

    func updateUIView(_ uiView: RoomCaptureView, context: Context) {
        if shouldStop && !context.coordinator.didTriggerStop {
            context.coordinator.didTriggerStop = true
            uiView.captureSession.stop()
        }
    }

    static func dismantleUIView(_ uiView: RoomCaptureView, coordinator: Coordinator) {
        if !coordinator.didTriggerStop {
            coordinator.didTriggerStop = true
            uiView.captureSession.stop()
        }
    }

    final class Coordinator: NSObject, RoomCaptureViewDelegate {
        let onResult: (CapturedRoom) -> Void
        let onError: (Error) -> Void
        weak var captureView: RoomCaptureView?
        var didTriggerStop = false

        init(onResult: @escaping (CapturedRoom) -> Void, onError: @escaping (Error) -> Void) {
            self.onResult = onResult
            self.onError = onError
            super.init()
        }

        // Required because RoomCaptureViewDelegate inherits from NSCoding.
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        func encode(with coder: NSCoder) {}

        func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: (any Error)?) -> Bool {
            if let error {
                DispatchQueue.main.async {
                    self.onError(error)
                }
                return false
            }
            return true
        }

        func captureView(didPresent processedResult: CapturedRoom, error: (any Error)?) {
            DispatchQueue.main.async {
                if let error {
                    self.onError(error)
                } else {
                    self.onResult(processedResult)
                }
            }
        }
    }
}
