import PhotosUI
import SwiftUI

/// Scanning from a photo you already have. The only path without a camera (the Simulator) or
/// camera permission, so it's a full screen of its own rather than an error state.
struct LibraryScanView: View {
    let cameraStatus: CameraModel.Status
    let failure: ScanFailure?
    @Binding var pickerItem: PhotosPickerItem?

    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .largeTitle) private var badgeSize: CGFloat = 72

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: badgeSize * 0.45))
                        .foregroundStyle(.tint)
                        .frame(width: badgeSize, height: badgeSize)
                        .background(Theme.Palette.blush, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Choose a photo of your face")
                            .font(Theme.Typography.title)
                            .accessibilityAddTraits(.isHeader)
                        Text("A recent, clear photo works best. It's measured on this iPhone and never uploaded.")
                            .foregroundStyle(.secondary)
                            .lineSpacing(Theme.Typography.lineSpacing)
                    }
                }

                if let failure {
                    FailureCallout(failure: failure)
                }

                VStack(alignment: .leading, spacing: 20) {
                    NoteRow(
                        symbol: "sun.max",
                        title: "Soft, even light",
                        text: "Daylight from a window in front of you gives the truest colours."
                    )
                    NoteRow(
                        symbol: "face.smiling",
                        title: "Straight on",
                        text: "Face the camera with your eyes open and lips relaxed."
                    )
                    NoteRow(
                        symbol: "camera.filters",
                        title: "No filters",
                        text: "Skip beauty modes and filters, and makeup if you can."
                    )
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .softCard(radius: Theme.Radius.inner)

                cameraNote
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .bottomAction {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                PrimaryLabel(title: "Choose a photo", systemImage: "photo.on.rectangle")
            }
            .primaryButtonStyle()
        }
        .themedScreen()
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var cameraNote: some View {
        switch cameraStatus {
        case .denied:
            VStack(alignment: .leading, spacing: 8) {
                NoteRow(
                    symbol: "camera",
                    title: "Camera access is off",
                    text: "To take a photo here instead, allow camera access in Settings."
                )
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .font(Theme.Typography.subheadlineEmphasis)
                .padding(.leading, 40)
            }
        case .restricted:
            NoteRow(
                symbol: "camera",
                title: "The camera is restricted",
                text: "Camera access is limited on this iPhone (for example by Screen Time), so choose a photo instead."
            )
        case .failed:
            NoteRow(
                symbol: "camera",
                title: "The camera didn't start",
                text: "You can still choose a photo you already have."
            )
        case .checking, .live, .unavailable:
            EmptyView()
        }
    }
}

#Preview("No camera") {
    NavigationStack {
        LibraryScanView(cameraStatus: .unavailable, failure: nil, pickerItem: .constant(nil))
    }
}

#Preview("Camera denied, last photo had no face") {
    NavigationStack {
        LibraryScanView(cameraStatus: .denied, failure: .noFace, pickerItem: .constant(nil))
    }
}
