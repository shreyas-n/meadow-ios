//
//  DevicePage.swift
//  MeadowHub
//
//  meadow-web's /app/device (Figma "Root – device"): a preview of the Meadow
//  with its wallpaper, its name (tap to rename), shortcuts, location sharing
//  and device details.
//

import SwiftUI
import UIKit

@Observable
final class DevicePageStore {
    enum State: Equatable {
        case loading
        case failed(String)
        /// Signed in, but no Meadow activated.
        case noDevice
        case loaded(DeviceProfile)
    }

    private(set) var state: State = .loading
    private(set) var phoneNumber: String?
    private(set) var favoritesCount: Int?
    private(set) var wallpaper: UIImage?
    /// White clock on dark wallpapers, black on light ones (like the web).
    private(set) var wallpaperIsDark = false
    /// The media item `wallpaper` was loaded from, so a refresh only fetches it again when it changes.
    private var wallpaperMediaId: String?

    private let api: MeadowAPI
    private let vault: MediaVault

    init(api: MeadowAPI, vault: MediaVault) {
        self.api = api
        self.vault = vault
    }

    #if DEBUG
    private var isPreview = false

    static func preview(api: MeadowAPI, vault: MediaVault) -> DevicePageStore {
        let store = DevicePageStore(api: api, vault: vault)
        store.isPreview = true
        store.state = .loaded(DeviceProfile(
            id: "d", deviceName: "Daniel’s Meadow",
            createdAt: Date.now.timeIntervalSince1970 - 92 * 86_400,
            wallpaperMediaItemId: nil, activatedSerialNumber: "S9281LP20"
        ))
        store.phoneNumber = "+12066979136"
        store.favoritesCount = 3
        return store
    }
    #endif

    var profile: DeviceProfile? {
        if case .loaded(let profile) = state { return profile }
        return nil
    }

    func load() async {
        #if DEBUG
        if isPreview { return }
        #endif
        do {
            guard let profile = try await api.deviceProfile() else {
                state = .noDevice
                clearWallpaper()
                return
            }
            state = .loaded(profile)
            async let phone: Void = loadPhoneNumber(profile)
            async let favorites: Void = loadFavoritesCount()
            async let wallpaper: Void = loadWallpaper(profile)
            _ = await (phone, favorites, wallpaper)
        } catch {
            // Keep showing the Meadow if only a refresh failed.
            if profile == nil { state = .failed(error.localizedDescription) }
        }
    }

    func reset() {
        state = .loading
        phoneNumber = nil
        favoritesCount = nil
        clearWallpaper()
    }

    func rename(to name: String) async throws {
        guard let profile else { return }
        if let updated = try await api.renameDevice(deviceProfileId: profile.id, name: name) {
            state = .loaded(updated)
        }
    }

    private func loadPhoneNumber(_ profile: DeviceProfile) async {
        // No eSIM is normal; leave the row out.
        phoneNumber = try? await api.esimPhoneNumber(deviceProfileId: profile.id)
    }

    private func loadFavoritesCount() async {
        if let count = try? await api.favoriteContactsCount() { favoritesCount = count }
    }

    private func loadWallpaper(_ profile: DeviceProfile) async {
        guard let mediaId = profile.wallpaperMediaItemId else {
            clearWallpaper()
            return
        }
        // Already showing this one: keep it rather than fetching and fading it in again.
        if mediaId == wallpaperMediaId, wallpaper != nil { return }
        guard let item = try? await api.mediaInfo(mediaId: mediaId),
              let image = await vault.photo(item)
        else { return }
        wallpaperMediaId = mediaId
        wallpaperIsDark = image.isMostlyDark
        withAnimation(.easeOut(duration: 0.3)) { wallpaper = image }
    }

    private func clearWallpaper() {
        wallpaper = nil
        wallpaperMediaId = nil
        wallpaperIsDark = false
    }
}

struct DevicePage: View {
    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow
    @State private var store: DevicePageStore
    @State private var isRenaming = false
    @State private var showsReactivateSteps = false

    init(session: SessionStore) {
        // The session's store, so the page reopens with what it showed last time
        // (wallpaper included) while it refreshes.
        _store = State(initialValue: session.device)
    }

    init(store: DevicePageStore) {
        _store = State(initialValue: store)
    }

    var body: some View {
        Group {
            switch store.state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                VStack(spacing: 16) {
                    MeadowErrorText(message)
                    Button("Try again") { Task { await store.load() } }.meadowStyle(.tertiary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .noDevice:
                noDevice
            case .loaded(let profile):
                ScrollView { loaded(profile) }
            }
        }
        .meadowPageChrome()
        .task { await store.load() }
        .refreshable { await store.load() }
        // Back from Reactivate: show the Meadow that was just activated.
        .onChange(of: flow.activationCount) { Task { await store.load() } }
        .sheet(isPresented: $isRenaming) {
            TextEditSheet(
                title: "Rename",
                initialValue: store.profile?.deviceName ?? "",
                placeholder: "Your device",
                errorMessage: "Could not rename your Meadow, please try again"
            ) { name in
                try await store.rename(to: name)
            }
        }
        .sheet(isPresented: $showsReactivateSteps) { ReactivateStepsSheet() }
    }

    // MARK: Loaded

    private func loaded(_ profile: DeviceProfile) -> some View {
        VStack(spacing: 40) {
            VStack(spacing: 12) {
                DevicePreview(wallpaper: store.wallpaper, isDark: store.wallpaperIsDark)

                Button {
                    isRenaming = true
                } label: {
                    HStack(spacing: 8) {
                        // Balances the trailing pencil so the name stays centered.
                        Image(systemName: "pencil").hidden()
                        Text(profile.deviceName).meadowFont(.title3)
                        Image(systemName: "pencil")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.Meadow.textPrimary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(profile.deviceName), rename")
            }

            HStack(alignment: .top) {
                DeviceShortcut(title: "Locate", systemImage: "location.circle.fill", color: Color.Meadow.blue) { flow.push(.locate(profile)) }
                Spacer(minLength: 8)
                DeviceShortcut(title: "Wallpaper", systemImage: "photo.fill", color: Color.Meadow.red) { flow.push(.wallpaper(profile)) }
                Spacer(minLength: 8)
                DeviceShortcut(title: "Apps", systemImage: "square.grid.3x3.fill", color: Color.Meadow.orange) { flow.push(.apps(profile)) }
            }
            .padding(.horizontal, 32)

            VStack(spacing: 12) {
                MeadowPanel {
                    MeadowPanelButton(title: "Location sharing", caption: locationSharingCaption) {
                        flow.push(.locationSharing)
                    } leading: {
                        MeadowPanelIcon(systemName: "mappin.and.ellipse")
                    }
                }

                MeadowPanel {
                    MeadowPanelInfoRow(title: "Model", value: "Companion 1")
                    if let phone = store.phoneNumber {
                        MeadowPanelDivider()
                        MeadowPanelInfoRow(title: "Phone", value: PhoneNumberFormat.display(phone))
                    }
                    MeadowPanelDivider()
                    MeadowPanelInfoRow(title: "Activated", value: HomeFormatting.timeAgo(profile.createdAt))
                    if let serial = profile.activatedSerialNumber {
                        MeadowPanelDivider()
                        MeadowPanelInfoRow(title: "Serial number", value: serial)
                    }
                }

                Button("Reactivate") { flow.startSetupFromPage() }
                    .meadowStyle(.secondary)
                    .padding(.top, 12)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 32)
    }

    /// "3 people can see your location"; a placeholder line while it loads keeps the row's height.
    private var locationSharingCaption: String {
        guard let count = store.favoritesCount else { return " " }
        return count == 1 ? "1 person can see your location" : "\(count.formatted()) people can see your location"
    }

    // MARK: No Meadow

    private var noDevice: some View {
        VStack(spacing: 48) {
            Text("Let’s get set up!")
                .meadowFont(.title3)
                .foregroundStyle(Color.Meadow.textPrimary)

            VStack(spacing: 16) {
                Button("Activate your Meadow") { flow.startSetupFromPage() }
                    .meadowStyle()
                Text("or")
                    .meadowFont(.bodyRegular)
                    .foregroundStyle(Color.Meadow.textSecondary)
                Link(destination: URL(string: "https://meadow.so/product")!) {
                    Text("Purchase a Meadow")
                        .meadowFont(.bodyMedium)
                        .foregroundStyle(Color.Meadow.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color.Meadow.controlFill, in: .rect(cornerRadius: 12))
                }
                Button("Already activated one before? Reactivate it") { showsReactivateSteps = true }
                    .meadowStyle(.tertiary)
            }
            .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The Meadow render with its wallpaper and a lock-screen clock on the screen.
struct DevicePreview: View {
    let wallpaper: UIImage?
    let isDark: Bool
    /// The wallpaper editor shows "Blank" as the Meadow does: white.
    var blankIsWhite = false

    var body: some View {
        // Figma "Frame 527": 165×180, screen inset 17pt left/right, 18pt top.
        Image("DeviceFrame")
            .resizable()
            .frame(width: 165, height: 180)
            .overlay(alignment: .top) {
                ZStack {
                    blankIsWhite ? Color.white : Color.Meadow.neutral100
                    if let wallpaper {
                        Image(uiImage: wallpaper)
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity)
                    }
                    TimelineView(.everyMinute) { context in
                        Text(Self.clock(context.date))
                            .font(.system(size: 34, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(isDark && wallpaper != nil ? Color.Meadow.neutral50 : .black.opacity(0.8))
                            .shadow(color: isDark && wallpaper != nil ? .black.opacity(0.3) : .clear, radius: 4)
                    }
                }
                .frame(width: 131, height: 131)
                .clipShape(.rect(cornerRadius: 7))
                .padding(.top, 18)
            }
            .accessibilityHidden(true)
    }

    /// Lock-screen style: 12-hour, no AM/PM ("4:20").
    static func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour = ((parts.hour ?? 0) + 11) % 12 + 1
        return "\(hour):\(String(format: "%02d", parts.minute ?? 0))"
    }
}

/// A 68pt rounded tile with a caption under it (Locate, Wallpaper, Apps).
private struct DeviceShortcut: View {
    let title: String
    let systemImage: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 28))
                    .foregroundStyle(Color.Meadow.neutral50)
                    .frame(width: 68, height: 68)
                    .background(color, in: .rect(cornerRadius: 16))
                Text(title)
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.textSecondary)
            }
        }
        .buttonStyle(.plain)
    }
}

/// meadow-web's ReactivateMeadowModal.
private struct ReactivateStepsSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let steps: [LocalizedStringKey] = [
        "Open your Meadow’s settings",
        "Tap into **General settings**",
        "Scroll and tap **Reactivate**",
        "Scan the QR with your phone!",
    ]

    var body: some View {
        VStack(spacing: 20) {
            Text("Reactivate your Meadow")
                .meadowFont(.title3)
                .padding(.bottom, 8)
            ForEach(steps.indices, id: \.self) { index in
                HStack(spacing: 12) {
                    Text("\(index + 1)")
                        .frame(width: 32, height: 32)
                        .background(Color.Meadow.neutral200, in: .circle)
                    Text(steps[index])
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .meadowFont(.bodyRegular)
            }
            Button("Got it") { dismiss() }
                .buttonStyle(MeadowButtonStyle(kind: .tertiary, tertiaryColor: Color.Meadow.textPrimary))
                .background(Color.Meadow.neutral200, in: .rect(cornerRadius: 12))
                .padding(.top, 8)
        }
        .foregroundStyle(Color.Meadow.textPrimary)
        .padding(24)
        .presentationDetents([.medium])
        .presentationBackground(Color.Meadow.background)
    }
}

enum PhoneNumberFormat {
    /// "(206) 697-9136" for US numbers; anything else unchanged (like the web).
    static func display(_ input: String) -> String {
        var digits = input.filter(\.isNumber)
        if digits.count == 11, digits.hasPrefix("1") { digits.removeFirst() }
        guard digits.count == 10 else { return input }
        let area = digits.prefix(3)
        let prefix = digits.dropFirst(3).prefix(3)
        let line = digits.suffix(4)
        return "(\(area)) \(prefix)-\(line)"
    }
}

extension UIImage {
    /// Average brightness below one half, sampled on a tiny copy.
    var isMostlyDark: Bool {
        let size = CGSize(width: 8, height: 8)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
        guard let cgImage = small.cgImage,
              let data = cgImage.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data)
        else { return false }

        let bytesPerPixel = cgImage.bitsPerPixel / 8
        guard bytesPerPixel >= 3 else { return false }
        var total = 0.0
        for y in 0..<cgImage.height {
            for x in 0..<cgImage.width {
                let i = y * cgImage.bytesPerRow + x * bytesPerPixel
                // The renderer's byte order is BGRA, so weight the color channels equally.
                total += (Double(bytes[i]) + Double(bytes[i + 1]) + Double(bytes[i + 2])) / 3
            }
        }
        return total / Double(cgImage.width * cgImage.height) < 128
    }
}

#Preview {
    let session = SessionStore()
    NavigationStack {
        DevicePage(store: .preview(api: session.api, vault: session.vault))
    }
    .environment(session)
    .environment(OnboardingFlow())
}
