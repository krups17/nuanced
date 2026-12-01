import PhotosUI
import SwiftUI

/// Camera when there is one and it's allowed; otherwise choosing a photo from the library.
struct ScanScreen: View {
    let model: AppModel
    @State private var camera = CameraModel()
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        Group {
            if model.flow.isAnalysing {
                AnalysingView(preview: model.preview)
            } else {
                switch camera.status {
                case .live:
                    CameraScanView(camera: camera, failure: model.flow.failure, pickerItem: $pickerItem) {
                        model.scan { [camera] in try await camera.capture() }
                    }
                case .checking:
                    Color.black.ignoresSafeArea()
                case .denied, .unavailable, .failed:
                    LibraryScanView(cameraStatus: camera.status, failure: model.flow.failure, pickerItem: $pickerItem)
                }
            }
        }
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil
            model.scan {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw PhotoLoader.LoadError.unreadable
                }
                return data
            }
        }
    }
}

/// The chosen photo, dimmed, while it's measured.
struct AnalysingView: View {
    let preview: CGImage?

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            if let preview {
                Image(decorative: preview, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.horizontal, 40)
            }
            VStack(spacing: 12) {
                ProgressView()
                Text(preview == nil ? "Opening your photo…" : "Measuring your colours…")
                    .font(.headline)
            }
            .accessibilityElement(children: .combine)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .navigationBarBackButtonHidden()
    }
}

/// Why the last attempt didn't work, inline rather than as an alert.
struct FailureCallout: View {
    let failure: ScanFailure

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(failure.title).font(.headline)
                Text(failure.message).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "exclamationmark.circle")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
