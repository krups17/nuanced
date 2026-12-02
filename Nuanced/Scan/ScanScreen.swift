import PhotosUI
import SwiftUI

/// Camera when there is one and it's allowed; otherwise choosing a photo from the library.
struct ScanScreen: View {
    let model: AppModel
    @State private var camera = CameraModel()
    @State private var pickerItem: PhotosPickerItem?
    @State private var isPickerPresented = false

    var body: some View {
        Group {
            if model.flow.isAnalysing {
                AnalysingView(preview: model.preview, onCancel: model.cancelScan)
            } else {
                switch camera.status {
                case .live:
                    CameraScanView(
                        camera: camera, failure: model.flow.failure,
                        onChoosePhoto: { isPickerPresented = true }
                    ) {
                        // Taken now, before "Measuring" pauses the camera, so the pause can't cut it off.
                        let photo = camera.capture()
                        model.scan { try await photo.value }
                    }
                case .checking:
                    Color.black.ignoresSafeArea()
                case .denied, .restricted, .unavailable, .failed:
                    LibraryScanView(cameraStatus: camera.status, failure: model.flow.failure, pickerItem: $pickerItem)
                }
            }
        }
        .photosPicker(isPresented: $isPickerPresented, selection: $pickerItem, matching: .images)
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        // The camera only runs while its view is showing: not while a photo is measured or picked.
        .onChange(of: model.flow.isAnalysing) { _, analysing in
            if analysing { camera.stop() } else { resumeCamera() }
        }
        .onChange(of: isPickerPresented) { _, presented in
            if presented { camera.stop() } else { resumeCamera() }
        }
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

    /// Checked when the task runs, after the picker's selection has started a scan, if it did. Not
    /// once results have been pushed over this screen.
    private func resumeCamera() {
        Task {
            guard camera.status == .live, model.path.last == .scan, !model.flow.isAnalysing,
                  !isPickerPresented, pickerItem == nil
            else { return }
            await camera.start()
        }
    }
}

/// The chosen photo, dimmed, while it's measured.
struct AnalysingView: View {
    let preview: CGImage?
    var onCancel: () -> Void = {}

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
                    .font(Theme.Typography.headline)
            }
            .accessibilityElement(children: .combine)
            // A photo stored in iCloud can take a while to download.
            if preview == nil {
                Button("Cancel", action: onCancel)
                    .font(Theme.Typography.subheadlineEmphasis)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .themedScreen()
        .navigationBarBackButtonHidden()
    }
}

/// Why the last attempt didn't work, inline rather than as an alert.
struct FailureCallout: View {
    let failure: ScanFailure

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(failure.title).font(Theme.Typography.headline)
                Text(failure.message).font(Theme.Typography.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(.tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .softCard(radius: Theme.Radius.inner)
        .accessibilityElement(children: .combine)
    }
}
