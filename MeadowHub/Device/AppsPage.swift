//
//  AppsPage.swift
//  MeadowHub
//
//  meadow-web's /app/device/apps: which music apps the Meadow shows.
//

import SwiftUI

struct MeadowApp: Identifiable {
    let id: String
    let name: String
    let icon: URL

    /// meadow-web's appOptions (use-app-toggler.ts).
    static let all: [MeadowApp] = [
        MeadowApp(id: "spotify", name: "Spotify", icon: URL(string: "https://play-lh.googleusercontent.com/7ynvVIRdhJNAngCg_GI7i8TtH8BqkJYmffeUHsG-mJOdzt1XLvGmbsKuc5Q1SInBjDKN=w480-h960-rw")!),
        MeadowApp(id: "appleMusic", name: "Apple Music", icon: URL(string: "https://play-lh.googleusercontent.com/mOkjjo5Rzcpk7BsHrsLWnqVadUK1FlLd2-UlQvYkLL4E9A0LpyODNIQinXPfUMjUrbE=w480-h960-rw")!),
        MeadowApp(id: "audible", name: "Audible", icon: URL(string: "https://play-lh.googleusercontent.com/pwzZK-7oQexraeU0mOrQgFIck-QSS89rH0eWjehctp8XskRSpixPNVlA0YYlRXHbA2Iz=w480-h960-rw")!),
    ]
}

struct AppsPage: View {
    let device: DeviceProfile
    let api: MeadowAPI

    @State private var enabled: Set<String>
    @State private var isSaving = false
    @State private var error: String?
    @State private var showsSaved = false

    init(device: DeviceProfile, api: MeadowAPI) {
        self.device = device
        self.api = api
        _enabled = State(initialValue: Set(device.enabledApps ?? []))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Music")
                .meadowFont(.bodyMedium)
                .foregroundStyle(Color.Meadow.textPrimary)
            MeadowPanel {
                ForEach(Array(MeadowApp.all.enumerated()), id: \.element.id) { index, app in
                    if index > 0 { MeadowPanelDivider(leadingInset: 68) }
                    Toggle(isOn: binding(app.id)) {
                        HStack(spacing: 12) {
                            AsyncImage(url: app.icon) { image in
                                image.resizable()
                            } placeholder: {
                                Color.Meadow.neutral200
                            }
                            .frame(width: 40, height: 40)
                            .clipShape(.rect(cornerRadius: 8))
                            Text(app.name)
                                .meadowFont(.bodyRegular)
                                .foregroundStyle(Color.Meadow.textPrimary)
                        }
                    }
                    .tint(Color.Meadow.green)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 72)
                }
            }

            Spacer()

            if let error { MeadowErrorText(error).frame(maxWidth: .infinity) }
            Button("Save changes") { Task { await save() } }
                .meadowStyle(.success, isLoading: isSaving)
        }
        .padding(16)
        .meadowPageChrome(title: "Pick apps")
        .alert("Apps updated", isPresented: $showsSaved) {
            Button("OK") {}
        } message: {
            Text("Your apps have been updated and will sync to your device shortly.")
        }
    }

    private func binding(_ id: String) -> Binding<Bool> {
        Binding {
            enabled.contains(id)
        } set: { isOn in
            if isOn { enabled.insert(id) } else { enabled.remove(id) }
        }
    }

    private func save() async {
        isSaving = true
        error = nil
        do {
            // Keep the web's order.
            let apps = MeadowApp.all.map(\.id).filter(enabled.contains) + enabled.subtracting(MeadowApp.all.map(\.id)).sorted()
            try await api.updateEnabledApps(deviceProfileId: device.id, apps: apps)
            showsSaved = true
        } catch {
            self.error = error.localizedDescription
        }
        isSaving = false
    }
}
