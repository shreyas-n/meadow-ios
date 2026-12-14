//
//  LocatePage.swift
//  MeadowHub
//
//  meadow-web's /app/device/locate (Figma "Locate"): asks the Meadow where it
//  is, shows it on a map, and can play a sound on it.
//
//  The Meadow encrypts its report to a one-off RSA key we send with the
//  request, so only this phone can read the location.
//

import MapKit
import SwiftUI

@Observable
final class LocateStore {
    struct Location: Equatable {
        let coordinate: CLLocationCoordinate2D
        let address: String?
        let battery: Int?
        let updatedAt: Double

        static func == (a: Location, b: Location) -> Bool {
            a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
                && a.address == b.address && a.battery == b.battery && a.updatedAt == b.updatedAt
        }
    }

    enum AlertState: Equatable {
        case stopped
        case requested
        case playing
    }

    private(set) var location: Location?
    private(set) var isLocating = false
    /// "We couldn't locate your Meadow…"
    private(set) var notFound = false
    private(set) var error: String?
    private(set) var alert: AlertState = .stopped
    private(set) var alertError: String?

    private let api: MeadowAPI
    let deviceProfileId: String

    init(api: MeadowAPI, deviceProfileId: String) {
        self.api = api
        self.deviceProfileId = deviceProfileId
    }

    #if DEBUG
    private var isPreview = false

    static func preview(api: MeadowAPI) -> LocateStore {
        let store = LocateStore(api: api, deviceProfileId: "d")
        store.isPreview = true
        store.location = Location(
            coordinate: .init(latitude: 37.8005, longitude: -122.4235),
            address: "2255 Mason St, San Francisco, CA 94133",
            battery: 75, updatedAt: Date.now.timeIntervalSince1970 - 60
        )
        return store
    }
    #endif

    /// Same as the web: ask, then poll every 1.5s for up to a minute.
    func locate() async {
        #if DEBUG
        if isPreview { return }
        #endif
        guard !isLocating else { return }
        isLocating = true
        error = nil
        defer { isLocating = false }

        let since = Int(Date.now.timeIntervalSince1970)
        do {
            let (privateKey, publicKey) = try MeadowCrypto.makeKeyPair()
            try await api.requestDeviceStatus(deviceProfileId: deviceProfileId, publicKey: publicKey)

            let deadline = Date.now.addingTimeInterval(60)
            while Date.now < deadline {
                try Task.checkCancellation()
                if let status = try? await api.retrieveDeviceStatus(since: since, publicKey: publicKey) {
                    if let location = Self.decrypt(status, privateKey: privateKey) {
                        notFound = false
                        withAnimation { self.location = location }
                    } else if location == nil {
                        notFound = true
                    }
                    return
                }
                try await Task.sleep(for: .seconds(1.5))
            }
            if location == nil { notFound = true }
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
            if location == nil { notFound = true }
        }
    }

    func playAlert() async {
        #if DEBUG
        if isPreview { alert = .playing; return }
        #endif
        alert = .requested
        alertError = nil
        do {
            let request = try await api.playAlert(deviceProfileId: deviceProfileId)
            let deadline = Date.now.addingTimeInterval(60)
            while Date.now < deadline {
                try await Task.sleep(for: .seconds(1.5))
                let status = (try? await api.alert(id: request.id))?.status ?? "requested"
                alert = status == "playing" ? .playing : status == "stopped" ? .stopped : .requested
                if alert == .stopped { return }
            }
            alert = .stopped
            alertError = "Timed out"
        } catch is CancellationError {
            alert = .stopped
        } catch {
            alert = .stopped
            alertError = error.localizedDescription
        }
    }

    private static func decrypt(_ status: DeviceStatus, privateKey: SecKey) -> Location? {
        func field(_ value: String?) -> String? {
            value.flatMap { try? MeadowCrypto.decryptString($0, privateKey: privateKey) }
        }
        guard let latitude = field(status.latitude).flatMap(Double.init),
              let longitude = field(status.longitude).flatMap(Double.init)
        else { return nil }
        return Location(
            coordinate: .init(latitude: latitude, longitude: longitude),
            address: field(status.address) ?? field(status.neighborhood),
            battery: status.batteryPercentage.map { Int($0.rounded()) },
            updatedAt: status.updatedAt
        )
    }
}

struct LocatePage: View {
    let deviceName: String
    @State private var store: LocateStore
    @State private var camera: MapCameraPosition = .automatic
    @Environment(\.openURL) private var openURL

    init(device: DeviceProfile, session: SessionStore) {
        deviceName = device.deviceName
        _store = State(initialValue: LocateStore(api: session.api, deviceProfileId: device.id))
    }

    init(deviceName: String, store: LocateStore) {
        self.deviceName = deviceName
        _store = State(initialValue: store)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                MeadowPanel { deviceRow }
                map
                MeadowPanel { actions }
                if let error = store.error {
                    MeadowErrorText(error)
                }
            }
            .padding(16)
        }
        .meadowPageChrome(title: "Locate")
        .task { await store.locate() }
        .onChange(of: store.location) { _, location in
            guard let location else { return }
            camera = .region(MKCoordinateRegion(center: location.coordinate, latitudinalMeters: 900, longitudinalMeters: 900))
        }
    }

    // MARK: Rows

    private var deviceRow: some View {
        HStack(spacing: 12) {
            Image("MeadowFrontAngle")
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(deviceName)
                    .meadowFont(.bodyRegular)
                    .foregroundStyle(Color.Meadow.textPrimary)
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    Text(caption(now: context.date))
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.textSecondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let battery = store.location?.battery {
                HStack(spacing: 6) {
                    Text("\(battery)%")
                    Image(systemName: Self.batterySymbol(battery))
                }
                .meadowFont(.footnote1)
                .foregroundStyle(Color.Meadow.textSecondary)
                .accessibilityLabel("Battery \(battery) percent")
            }
        }
        .padding(16)
    }

    private func caption(now: Date) -> String {
        if store.notFound && store.location == nil { return "Location not found" }
        guard let location = store.location, !store.isLocating else { return "Locating" }
        let seconds = now.timeIntervalSince1970 - location.updatedAt
        if seconds < 60 { return "Located just now" }
        return "Located \(HomeFormatting.timeAgo(location.updatedAt, now: now).lowercased())"
    }

    @ViewBuilder
    private var map: some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        Group {
            if let location = store.location {
                Map(position: $camera, interactionModes: [.pan, .zoom]) {
                    Annotation(deviceName, coordinate: location.coordinate, anchor: .center) {
                        Image("MeadowFrontAngle")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 26, height: 26)
                            .frame(width: 40, height: 40)
                            .background(Color.Meadow.neutral300.opacity(0.9), in: .circle)
                    }
                    .annotationTitles(.hidden)
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .overlay(alignment: .bottom) {
                    if let address = location.address {
                        HStack(spacing: 12) {
                            Text(address)
                                .meadowFont(.bodyRegular)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "mappin")
                                .font(.system(size: 17, weight: .semibold))
                        }
                        .foregroundStyle(Color.Meadow.textPrimary)
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .background(Color.Meadow.surface, in: .rect(cornerRadius: 12))
                        .padding(8)
                        .onTapGesture { openDirections(location) }
                    }
                }
                .onAppear {
                    camera = .region(MKCoordinateRegion(center: location.coordinate, latitudinalMeters: 900, longitudinalMeters: 900))
                }
            } else if store.notFound && !store.isLocating {
                Text("We couldn’t locate your Meadow. It may be unreachable or out of battery.")
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.Meadow.neutral200)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.Meadow.neutral200)
            }
        }
        .frame(height: 240)
        .clipShape(shape)
    }

    private var actions: some View {
        let enabled = store.location != nil && !store.isLocating
        return VStack(spacing: 0) {
            LocateActionRow(title: "Refresh status", systemImage: "arrow.triangle.2.circlepath", enabled: !store.isLocating) {
                Task { await store.locate() }
            }
            MeadowPanelDivider()
            LocateActionRow(title: "Get directions", systemImage: "location.north.fill", enabled: enabled) {
                if let location = store.location { openDirections(location) }
            }
            MeadowPanelDivider()
            LocateActionRow(
                title: "Play alert sound",
                caption: store.alertError ?? alertCaption,
                captionColor: store.alertError != nil ? Color.Meadow.danger
                    : store.alert == .playing ? Color.Meadow.green : Color.Meadow.textSecondary,
                enabled: enabled && store.alert == .stopped
            ) {
                Task { await store.playAlert() }
            } trailing: {
                switch store.alert {
                case .stopped: Image(systemName: "play.fill")
                case .requested: ProgressView()
                case .playing:
                    Image(systemName: "waveform")
                        .foregroundStyle(Color.Meadow.green)
                        .symbolEffect(.variableColor.iterative)
                }
            }
        }
    }

    private var alertCaption: String {
        switch store.alert {
        case .stopped: "Not playing"
        case .requested: "Connecting to device"
        case .playing: "Playing now"
        }
    }

    private func openDirections(_ location: LocateStore.Location) {
        let item = MKMapItem(location: CLLocation(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude), address: nil)
        item.name = deviceName
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    static func batterySymbol(_ percent: Int) -> String {
        switch percent {
        case 90...: "battery.100percent"
        case 60..<90: "battery.75percent"
        case 35..<60: "battery.50percent"
        case 10..<35: "battery.25percent"
        default: "battery.0percent"
        }
    }
}

/// "Refresh status ⟳": a panel row with the icon on the right.
private struct LocateActionRow<Trailing: View>: View {
    let title: String
    var caption: String?
    var captionColor: Color = Color.Meadow.textSecondary
    let enabled: Bool
    let action: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .meadowFont(.bodyRegular)
                        .foregroundStyle(enabled ? Color.Meadow.textPrimary : Color.Meadow.textSecondary)
                    if let caption {
                        Text(caption)
                            .meadowFont(.footnote1)
                            .foregroundStyle(enabled ? captionColor : Color.Meadow.neutral300)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(enabled ? Color.Meadow.textPrimary : Color.Meadow.neutral300)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: caption == nil ? 56 : 64)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

extension LocateActionRow where Trailing == Image {
    init(title: String, systemImage: String, enabled: Bool, action: @escaping () -> Void) {
        self.init(title: title, enabled: enabled, action: action) { Image(systemName: systemImage) }
    }
}

#Preview {
    let session = SessionStore()
    NavigationStack {
        LocatePage(deviceName: "Shreyas’ Meadow", store: .preview(api: session.api))
    }
    .environment(session)
}
