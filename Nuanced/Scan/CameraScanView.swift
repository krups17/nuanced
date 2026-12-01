import AVFoundation
import PhotosUI
import SwiftUI

/// The live front camera with a face oval, plain-language guidance and a shutter.
struct CameraScanView: View {
    let camera: CameraModel
    let failure: ScanFailure?
    @Binding var pickerItem: PhotosPickerItem?
    let onCapture: () -> Void

    var body: some View {
        ZStack {
            // The preview and the oval share one full-screen geometry, which the model uses to
            // find the oval within each frame.
            GeometryReader { geometry in
                ZStack {
                    CameraPreview(session: camera.session.captureSession)
                    OvalScrim(oval: GuideGeometry.oval(in: geometry.size), isReady: camera.guidance.isReady)
                }
                .onAppear { camera.viewSize = geometry.size }
                .onChange(of: geometry.size) { _, size in camera.viewSize = size }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)

            VStack(spacing: 20) {
                GuidanceBadge(guidance: camera.guidance)
                Spacer()
                if let failure {
                    FailureCallout(failure: failure)
                }
                ShutterButton(isBusy: camera.isCapturing, action: onCapture)
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Text("Choose a photo instead")
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 8)
                }
                .tint(.white)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct GuidanceBadge: View {
    let guidance: LiveGuidance

    var body: some View {
        Label(guidance.text, systemImage: guidance.symbol)
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
            .animation(.easeInOut(duration: 0.2), value: guidance)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Dims everything outside the oval. Readiness is shown by a heavier outline as well as by the
/// guidance text, never by colour.
private struct OvalScrim: View {
    let oval: CGRect
    let isReady: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: geometry.size))
                    path.addEllipse(in: oval)
                }
                .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
                Path { path in path.addEllipse(in: oval) }
                    .stroke(.white, lineWidth: isReady ? 5 : 2)
                    .animation(.easeInOut(duration: 0.2), value: isReady)
            }
        }
    }
}

private struct ShutterButton: View {
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(.white, lineWidth: 4).frame(width: 78, height: 78)
                Circle().fill(.white).frame(width: 64, height: 64)
            }
            .contentShape(Circle())
        }
        .buttonStyle(ShutterPressStyle())
        .disabled(isBusy)
        .accessibilityLabel("Take photo")
    }
}

private struct ShutterPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        // Safe: `layerClass` guarantees the type.
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        override func layoutSubviews() {
            super.layoutSubviews()
            if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
    }
}
