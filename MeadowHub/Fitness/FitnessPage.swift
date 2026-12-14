//
//  FitnessPage.swift
//  MeadowHub
//
//  meadow-web's /app/workouts (Figma "Fitness"): Activities (this week, then
//  everything) and Routes (search, import a .gpx), switched at the bottom.
//

import SwiftUI
import UniformTypeIdentifiers

struct FitnessPage: View {
    let store: FitnessStore
    @Environment(OnboardingFlow.self) private var flow

    enum Tab: String, CaseIterable {
        case activities = "Activities"
        case routes = "Routes"
    }

    @State private var tab: Tab = .activities
    @State private var query = ""
    @State private var isAddingRoute = false
    @State private var toast: String?

    var body: some View {
        Group {
            switch tab {
            case .activities: activities
            case .routes: routes
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .meadowPageChrome(title: "Fitness")
        .safeAreaInset(edge: .bottom) {
            Picker("Show", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .frame(width: 260)
            .padding(6)
            .glassEffect(.regular, in: .capsule)
            .padding(.bottom, 8)
        }
        .task { await store.refreshWorkouts() }
        .task(id: query) {
            // Debounced like the web (300ms).
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            await store.searchRoutes(query)
        }
        .sheet(isPresented: $isAddingRoute) {
            NavigationStack {
                AddRouteSheet(store: store) { route in
                    isAddingRoute = false
                    showToast("Saved \(route.name)!")
                    flow.push(.fitnessRoute(id: route.id))
                }
            }
            .presentationDetents([.medium, .large])
        }
        .overlay {
            if let toast {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark").font(.system(size: 40, weight: .semibold))
                    Text(toast).meadowFont(.title2).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.55))
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast)
    }

    // MARK: Activities

    @ViewBuilder
    private var activities: some View {
        switch store.workoutsState {
        case .idle, .loading:
            ProgressView()
        case .failed:
            message("Could not load your workouts, please try again")
        case .loaded where store.workouts.isEmpty:
            message("You haven’t made a workout yet! Record one on your Meadow to see it show up here.")
        case .loaded:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(FitnessFormatting.groups(store.workouts), id: \.title) { group in
                        section(group.title) {
                            ForEach(Array(group.items.enumerated()), id: \.element.id) { index, workout in
                                if index > 0 { MeadowPanelDivider(leadingInset: 52) }
                                FitnessRow(
                                    symbol: FitnessFormatting.symbol(workout.workoutType),
                                    title: workout.name,
                                    caption: "\(FitnessFormatting.miles(workout.distanceMeters))mi  –  \(FitnessFormatting.pace(durationMS: workout.durationMS, meters: workout.distanceMeters))/mi",
                                    trailing: FitnessFormatting.listDate(workout.createdAt)
                                ) {
                                    flow.push(.workout(id: workout.id))
                                }
                                .onAppear {
                                    if workout.id == store.workouts.last?.id { Task { await store.loadMoreWorkouts() } }
                                }
                            }
                        }
                    }
                    if store.workoutsCursor != nil { ProgressView().frame(maxWidth: .infinity) }
                }
                .padding(16)
            }
            .refreshable { await store.refreshWorkouts() }
        }
    }

    // MARK: Routes

    private var routes: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.Meadow.textSecondary)
                    TextField("Search", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if store.isSearching {
                        ProgressView().controlSize(.small)
                    } else if !query.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(Color.Meadow.textSecondary)
                    }
                }
                .meadowFont(.bodyRegular)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(Color.Meadow.surface, in: .rect(cornerRadius: 12))

                Button {
                    isAddingRoute = true
                } label: {
                    Label("Add a route", systemImage: "plus")
                }
                .meadowStyle(.accent)

                routeList
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.searchRoutes(query) }
    }

    @ViewBuilder
    private var routeList: some View {
        switch store.routesState {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity).padding(40)
        case .failed:
            message("Could not load your routes, please try again")
        case .loaded where store.routes.isEmpty:
            message(store.routesQuery.isEmpty
                    ? "You haven’t saved a route yet! Create one on your Meadow to see it show up here."
                    : "No routes match “\(store.routesQuery)”")
                .padding(.top, 24)
        case .loaded:
            section(store.routesQuery.isEmpty ? "Recents" : "Results") {
                ForEach(Array(store.routes.enumerated()), id: \.element.id) { index, route in
                    if index > 0 { MeadowPanelDivider(leadingInset: 52) }
                    FitnessRow(
                        symbol: FitnessFormatting.symbol(route.workoutType),
                        title: route.name,
                        caption: "\(FitnessFormatting.miles(route.distanceMeters))mi  –  \(FitnessFormatting.feet(route.altitudeGainMeters))ft",
                        trailing: nil
                    ) {
                        flow.push(.fitnessRoute(id: route.id))
                    }
                    .onAppear {
                        if route.id == store.routes.last?.id { Task { await store.loadMoreRoutes() } }
                    }
                }
            }
            if store.routesCursor != nil { ProgressView().frame(maxWidth: .infinity) }
        }
    }

    // MARK: Pieces

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .meadowFont(.bodyMedium)
                .foregroundStyle(Color.Meadow.textPrimary)
                .accessibilityAddTraits(.isHeader)
            MeadowPanel { content() }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .meadowFont(.bodyRegular)
            .foregroundStyle(Color.Meadow.textSecondary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity)
    }

    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if toast == text { toast = nil }
        }
    }
}

/// A workout or route: activity icon, name, stats, and an optional date.
struct FitnessRow: View {
    let symbol: String
    let title: String
    let caption: String
    let trailing: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 17))
                    .foregroundStyle(Color.Meadow.textPrimary)
                    .frame(width: 24)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .meadowFont(.bodyRegular)
                        .foregroundStyle(Color.Meadow.textPrimary)
                    Text(caption)
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.textSecondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let trailing {
                    Text(trailing)
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.textSecondary)
                }
            }
            .padding(16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Figma "Add route": explains .gpx imports and picks the file.
private struct AddRouteSheet: View {
    let store: FitnessStore
    let onImported: (FitnessRoute) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isPicking = false
    @State private var importTask: Task<Void, Never>?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 20) {
            Text("To add a route to your Meadow, you’ll need to import a .gpx file from your maps app or AllTrails.")
                .meadowFont(.bodyRegular)
                .foregroundStyle(Color.Meadow.textPrimary)
                .multilineTextAlignment(.center)
            NavigationLink {
                RouteImportHelpPage()
            } label: {
                Label("How do I import a route?", systemImage: "info.circle.fill")
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.textSecondary)
            }
            Spacer(minLength: 0)
            if let error { MeadowErrorText(error) }
            Button {
                isPicking = true
            } label: {
                Label("Import gpx", systemImage: "plus")
            }
            .meadowStyle(.accent, isLoading: importTask != nil)
            .disabled(importTask != nil)
        }
        .padding(24)
        .meadowPageChrome(title: "Add route")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") {
                    importTask?.cancel()
                    dismiss()
                }
            }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [UTType(filenameExtension: "gpx") ?? .xml, .xml]) { result in
            guard case .success(let url) = result else { return }
            importTask = Task {
                defer { importTask = nil }
                error = nil
                let didAccess = url.startAccessingSecurityScopedResource()
                defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    let route = try await store.importRoute(data)
                    onImported(route)
                } catch is CancellationError {
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }
}

/// "How to import a route": AllTrails' export steps, from the web.
struct RouteImportHelpPage: View {
    private let steps: [(title: String, image: String?, caption: String?)] = [
        ("Find your trail", "import_route_1", nil),
        ("Tap the … button", "import_route_2", nil),
        ("Select “export map file”", "import_route_3", nil),
        ("Export as “GPX Track”", "import_route_4", nil),
        ("Go back to “Import gpx” and select the .gpx file you got from AllTrails", "import_route_5", nil),
        ("You’re good to go!", nil, "Make sure your Meadow is connected to wifi so that your new route is synced when you go out!"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 8) {
                            Text("\(index + 1)")
                                .meadowFont(.bodyRegular)
                                .frame(width: 32, height: 32)
                                .background(Color.Meadow.neutral200, in: .circle)
                            if index < steps.count - 1 {
                                Capsule().fill(Color.Meadow.neutral200).frame(width: 2)
                            }
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(step.title).meadowFont(.bodyRegular).padding(.top, 5)
                            if let image = step.image,
                               let url = URL(string: "https://d2m29x0tpv6anl.cloudfront.net/app/\(image).png") {
                                AsyncImage(url: url) { phase in
                                    if let image = phase.image {
                                        image.resizable().scaledToFit()
                                    } else {
                                        Color.Meadow.neutral200.aspectRatio(843.0 / 488, contentMode: .fit)
                                    }
                                }
                                .clipShape(.rect(cornerRadius: 8))
                                .padding(.bottom, 24)
                                .accessibilityHidden(true)
                            }
                            if let caption = step.caption {
                                Text(caption)
                                    .meadowFont(.footnote1)
                                    .foregroundStyle(Color.Meadow.textSecondary)
                            }
                        }
                    }
                    .foregroundStyle(Color.Meadow.textPrimary)
                }
            }
            .padding(16)
            .background(Color.Meadow.surface, in: .rect(cornerRadius: 16))
            .padding(16)
        }
        .meadowPageChrome(title: "How to import a route")
    }
}
