//
//  FitnessDetailPages.swift
//  MeadowHub
//
//  Figma "Morning run" and the route detail (meadow-web's WorkoutDetailInner
//  and RouteDetailInner): details, the map, rename / delete from the ••• menu,
//  and for workouts, uploading to Strava.
//

import MapKit
import SwiftUI

// MARK: Workout

struct WorkoutDetailPage: View {
    let id: String
    let store: FitnessStore
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.dismiss) private var dismiss

    @State private var workout: FitnessWorkout?
    @State private var track: [CLLocationCoordinate2D]?
    @State private var loadError: String?
    @State private var editing = FitnessEditing()
    @State private var strava = StravaUpload()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let workout {
                    detailSection {
                        DetailHeader(symbol: FitnessFormatting.symbol(workout.workoutType),
                                     title: workout.startNeighborhoodName ?? FitnessFormatting.workoutLabel(workout.workoutType),
                                     caption: FitnessFormatting.detailDate(workout.createdAt))
                        MeadowPanelDivider(leadingInset: 16)
                        StatRow(stats: [
                            ("Time", FitnessFormatting.duration(workout.durationMS)),
                            ("Distance", "\(FitnessFormatting.miles(workout.distanceMeters))mi"),
                            ("Pace", "\(FitnessFormatting.pace(durationMS: workout.durationMS, meters: workout.distanceMeters))/mi"),
                        ])
                    }
                    mapSection(track)
                    stravaSection
                } else if let loadError {
                    MeadowErrorText(loadError)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(16)
        }
        .meadowPageChrome(title: workout?.name ?? store.workout(id: id)?.name ?? "")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                FitnessMenu(editing: $editing)
            }
        }
        .fitnessEditing($editing, kind: "workout", currentName: workout?.name ?? "") { name in
            try await store.renameWorkout(id: id, to: name)
            workout?.name = name
        } delete: {
            try await store.deleteWorkout(id: id)
            dismiss()
        }
        .task { await load() }
        .task { await strava.loadStatus(workoutId: id, api: store.api) }
    }

    private var stravaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Strava").meadowFont(.bodyMedium)
                Spacer()
                if let finishedAt = strava.finishedAt, !strava.isUploading {
                    TimelineView(.periodic(from: .now, by: 60)) { _ in
                        Text("Uploaded \(Date(timeIntervalSince1970: finishedAt).formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))")
                            .meadowFont(.footnote1)
                            .foregroundStyle(Color.Meadow.green)
                    }
                }
            }
            .foregroundStyle(Color.Meadow.textPrimary)
            if strava.hasLoaded {
                Button(strava.isUploading ? "Uploading" : strava.finishedAt == nil ? "Upload" : "Re-upload") {
                    Task {
                        if await strava.isConnected(api: store.api) {
                            await strava.upload(workoutId: id, api: store.api)
                        } else {
                            flow.push(.strava)
                        }
                    }
                }
                .meadowStyle(strava.finishedAt == nil ? .primary : .secondary, isLoading: strava.isUploading)
                .disabled(strava.isUploading)
                if let error = strava.error { MeadowErrorText(error) }
            }
        }
        .animation(.default, value: strava.hasLoaded)
    }

    private func load() async {
        workout = store.workout(id: id) ?? workout
        do {
            let response = try await store.api.workoutWithGpx(id: id)
            workout = response.workout
            track = (try? await FitnessStore.track(at: response.url)) ?? []
        } catch {
            if workout == nil { loadError = "Could not load this workout, please try again" }
            track = track ?? []
        }
    }
}

/// Strava upload state for one workout (meadow-web's useWorkoutUpload).
@Observable
final class StravaUpload {
    private(set) var hasLoaded = false
    private(set) var isUploading = false
    private(set) var finishedAt: Double?
    private(set) var error: String?
    private var connected: Bool?

    func loadStatus(workoutId: String, api: MeadowAPI) async {
        let upload: WorkoutUpload? = (try? await api.activeWorkoutUpload(id: workoutId)) ?? nil
        finishedAt = upload?.finishedAt
        hasLoaded = true
        // Still going (e.g. started on the web): keep watching.
        if let upload, upload.finishedAt == nil {
            await poll(workoutId: workoutId, api: api)
        }
    }

    func isConnected(api: MeadowAPI) async -> Bool {
        if let connected { return connected }
        let account = try? await api.integration(platform: "strava")
        connected = account != nil
        return account != nil
    }

    func upload(workoutId: String, api: MeadowAPI) async {
        error = nil
        isUploading = true
        do {
            _ = try await api.uploadWorkout(id: workoutId, platform: "strava")
            await poll(workoutId: workoutId, api: api)
        } catch let APIError.server(_, message) where !message.isEmpty {
            error = message
            isUploading = false
        } catch {
            self.error = "Could not upload to Strava, please try again"
            isUploading = false
        }
    }

    /// Every 1.5s until it finishes, for up to a minute.
    private func poll(workoutId: String, api: MeadowAPI) async {
        isUploading = true
        defer { isUploading = false }
        let start = Date.now
        while !Task.isCancelled {
            if let upload = try? await api.activeWorkoutUpload(id: workoutId), let done = upload.finishedAt {
                finishedAt = done
                if upload.status?.lowercased().contains("fail") == true || upload.status == "error" {
                    error = "Strava didn’t accept this workout, please try again"
                }
                return
            }
            if Date.now.timeIntervalSince(start) > 60 {
                error = "Timed out"
                return
            }
            try? await Task.sleep(for: .seconds(1.5))
        }
    }
}

// MARK: Route

struct RouteDetailPage: View {
    let id: String
    let store: FitnessStore
    @Environment(\.dismiss) private var dismiss

    @State private var route: FitnessRoute?
    @State private var track: [CLLocationCoordinate2D]?
    @State private var loadError: String?
    @State private var editing = FitnessEditing()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let route {
                    detailSection {
                        DetailHeader(symbol: FitnessFormatting.symbol(route.workoutType),
                                     title: FitnessFormatting.workoutLabel(route.workoutType),
                                     caption: route.startNeighborhoodName)
                        MeadowPanelDivider(leadingInset: 16)
                        StatRow(stats: [
                            ("Distance", "\(FitnessFormatting.miles(route.distanceMeters))mi"),
                            ("Elevation Gain", "\(FitnessFormatting.feet(route.altitudeGainMeters))ft"),
                            ("Type", FitnessFormatting.routeLabel(route.routeType)),
                        ])
                    }
                    mapSection(track)
                } else if let loadError {
                    MeadowErrorText(loadError)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(16)
        }
        .meadowPageChrome(title: route?.name ?? store.route(id: id)?.name ?? "")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                FitnessMenu(editing: $editing)
            }
        }
        .fitnessEditing($editing, kind: "route", currentName: route?.name ?? "") { name in
            try await store.renameRoute(id: id, to: name)
            route?.name = name
        } delete: {
            try await store.deleteRoute(id: id)
            dismiss()
        }
        .task {
            route = store.route(id: id) ?? route
            do {
                let response = try await store.api.routeWithGpx(id: id)
                route = response.route
                track = (try? await FitnessStore.track(at: response.gpxUrl)) ?? []
            } catch {
                if route == nil { loadError = "Could not load this route, please try again" }
                track = track ?? []
            }
        }
    }
}

// MARK: Shared pieces

private func detailSection<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text("Details").meadowFont(.bodyMedium).foregroundStyle(Color.Meadow.textPrimary)
        MeadowPanel { content() }
    }
}

@ViewBuilder
private func mapSection(_ track: [CLLocationCoordinate2D]?) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text("Map").meadowFont(.bodyMedium).foregroundStyle(Color.Meadow.textPrimary)
        Group {
            if let track, track.count > 1 {
                TrackMap(track: track)
            } else if track == nil {
                Color.Meadow.neutral200.overlay { ProgressView() }
            } else {
                Color.Meadow.neutral200.overlay {
                    Text("No map for this one").meadowFont(.footnote1).foregroundStyle(Color.Meadow.textSecondary)
                }
            }
        }
        .frame(height: 250)
        .clipShape(.rect(cornerRadius: 12))
    }
}

private struct DetailHeader: View {
    let symbol: String
    let title: String
    let caption: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 24).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).meadowFont(.bodyRegular)
                if let caption {
                    Text(caption).meadowFont(.footnote1).foregroundStyle(Color.Meadow.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.Meadow.textPrimary)
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

private struct StatRow: View {
    let stats: [(title: String, value: String)]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(stats, id: \.title) { stat in
                VStack(spacing: 4) {
                    Text(stat.title).meadowFont(.footnote1).foregroundStyle(Color.Meadow.textSecondary)
                    Text(stat.value).meadowFont(.bodyRegular).foregroundStyle(Color.Meadow.textPrimary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
    }
}

/// The track in Meadow blue, start and end marked, framed to fit.
struct TrackMap: View {
    let track: [CLLocationCoordinate2D]

    var body: some View {
        Map(initialPosition: .rect(Self.rect(track))) {
            MapPolyline(coordinates: track)
                .stroke(Color.Meadow.blue, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            if let start = track.first {
                Annotation("Start", coordinate: start) {
                    Circle().fill(Color.Meadow.green).stroke(.white, lineWidth: 2).frame(width: 14, height: 14)
                }
            }
            if let end = track.last, GPXTrack.meters(end, track[0]) > 30 {
                Annotation("Finish", coordinate: end) {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Color.Meadow.orange, in: .circle)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
    }

    static func rect(_ track: [CLLocationCoordinate2D]) -> MKMapRect {
        let points = track.map(MKMapPoint.init)
        let xs = points.map(\.x), ys = points.map(\.y)
        let rect = MKMapRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        let pad = max(rect.width, rect.height) * 0.15 + 200
        return rect.insetBy(dx: -pad, dy: -pad)
    }
}

// MARK: Rename / delete

struct FitnessEditing {
    var isRenaming = false
    var isConfirmingDelete = false
    var newName = ""
    var error: String?
}

private struct FitnessMenu: View {
    @Binding var editing: FitnessEditing

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("Rename", systemImage: "pencil") { editing.isRenaming = true }
            Button("Delete", systemImage: "trash", role: .destructive) { editing.isConfirmingDelete = true }
        }
    }
}

extension View {
    fileprivate func fitnessEditing(
        _ editing: Binding<FitnessEditing>,
        kind: String,
        currentName: String,
        rename: @escaping (String) async throws -> Void,
        delete: @escaping () async throws -> Void
    ) -> some View {
        self
            .alert("Rename \(kind)", isPresented: editing.isRenaming) {
                TextField("Name", text: editing.newName)
                Button("Save") {
                    let name = editing.wrappedValue.newName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    Task {
                        do { try await rename(name) } catch { editing.wrappedValue.error = "Could not rename this \(kind), please try again" }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Delete \(kind)", isPresented: editing.isConfirmingDelete) {
                Button("Delete", role: .destructive) {
                    Task {
                        do { try await delete() } catch { editing.wrappedValue.error = "Could not delete this \(kind), please try again" }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to delete this \(kind)? This will permanently remove the \(kind) and its data.")
            }
            .alert("Something went wrong", isPresented: Binding { editing.wrappedValue.error != nil } set: { if !$0 { editing.wrappedValue.error = nil } }) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(editing.wrappedValue.error ?? "")
            }
            .onChange(of: editing.wrappedValue.isRenaming) { _, isRenaming in
                if isRenaming { editing.wrappedValue.newName = currentName }
            }
    }
}
