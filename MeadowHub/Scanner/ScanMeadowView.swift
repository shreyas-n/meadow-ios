//
//  ScanMeadowView.swift
//  MeadowHub
//
//  "Scan your Meadow" (Figma: Onboarding / 06 Set up – Scan your Meadow).
//

import AVFoundation
import SwiftUI

struct ScanMeadowView: View {
    let onToken: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var scanError: String?
    @State private var isEnteringCode = false
    @State private var manualCode = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image("IconClose")
                        .frame(width: 40, height: 40)
                        .background(.white.opacity(0.15), in: .circle)
                }
                .accessibilityLabel("Close")
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            VStack(spacing: 12) {
                Text("Scan your Meadow")
                    .meadowFont(.title2)
                    .foregroundStyle(Color.Meadow.neutral50)
                    .accessibilityAddTraits(.isHeader)
                Text(caption)
                    .meadowFont(.bodyRegular)
                    .foregroundStyle(scanError == nil ? Color.Meadow.neutral300 : Color.Meadow.orange)
                    .multilineTextAlignment(.center)
                viewfinder
                if cameraStatus == .denied || cameraStatus == .restricted {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .meadowStyle()
                    .frame(maxWidth: 280)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 24)

            Spacer(minLength: 0)

            Button("Having trouble? Enter code manually") { isEnteringCode = true }
                .meadowStyle(.tertiary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.Meadow.neutral1000.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .alert("Enter your Meadow’s code", isPresented: $isEnteringCode) {
            TextField("Code", text: $manualCode)
                .keyboardType(.numberPad)
            Button("Cancel", role: .cancel) { manualCode = "" }
            Button("Continue") {
                handle(manualCode)
                manualCode = ""
            }
        } message: {
            Text("It’s the number under the QR code on your Meadow’s screen.")
        }
        .task {
            if cameraStatus == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
            }
        }
    }

    private var canScan: Bool {
        cameraStatus == .authorized && QRScannerView.isCameraAvailable
    }

    private var caption: String {
        if let scanError { return scanError }
        if cameraStatus == .denied || cameraStatus == .restricted {
            return "Camera access is off. Turn it on in Settings, or enter the code manually."
        }
        return "Point your camera at the QR code on your Meadow’s screen."
    }

    private var viewfinder: some View {
        ZStack {
            if canScan {
                QRScannerView(onCode: handle)
            } else {
                // Shown until the camera is available (and on the simulator).
                MeadowDeviceIllustration()
            }
        }
        .frame(width: 280, height: 280)
        .background(.white.opacity(0.08))
        .clipShape(.rect(cornerRadius: 24))
        .overlay { Image("ViewfinderCorners").accessibilityHidden(true) }
        .accessibilityElement()
        .accessibilityLabel("Camera viewfinder")
    }

    private func handle(_ scanned: String) {
        guard let token = RegistrationToken.parse(scanned) else {
            scanError = "That doesn’t look like a Meadow code. Try again?"
            return
        }
        scanError = nil
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onToken(token)
    }
}

/// A Meadow showing its activation QR code.
private struct MeadowDeviceIllustration: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 20.4)
            .fill(Color.Meadow.neutral50)
            .frame(width: 146.2, height: 146.2)
            .overlay { Image("ScanIllustrationQR") }
            .frame(width: 180.2, height: 200.6)
            .background(Color.Meadow.neutral1000, in: .rect(cornerRadius: 37.4))
            .accessibilityHidden(true)
    }
}

#Preview {
    ScanMeadowView { _ in }
}
