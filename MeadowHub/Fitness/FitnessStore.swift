//
//  FitnessStore.swift
//  MeadowHub
//
//  meadow-web's WorkoutsContext and RoutesContext: workouts and routes,
//  newest first, with search, renaming, deleting, Strava uploads and GPX
//  route imports.
//

import CoreLocation
import Foundation

@Observable
final class FitnessStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    // MARK: Workouts

    private(set) var workouts: [FitnessWorkout] = []
    private(set) var workoutsState: LoadState = .idle
    private(set) var workoutsCursor: String?
    private var isLoadingWorkouts = false

    // MARK: Routes

    private(set) var routes: [FitnessRoute] = []
    private(set) var routesState: LoadState = .idle
    private(set) var routesCursor: String?
    /// The search the routes were loaded for.
    private(set) var routesQuery = ""
    private(set) var isSearching = false
    private var isLoadingRoutes = false
    private var routesLoad = 0

    let api: MeadowAPI

    init(api: MeadowAPI) {
        self.api = api
    }

    func workout(id: String) -> FitnessWorkout? { workouts.first { $0.id == id } }
    func route(id: String) -> FitnessRoute? { routes.first { $0.id == id } }

    func refreshWorkouts() async {
        if workouts.isEmpty { workoutsState = .loading }
        do {
            let page = try await api.workouts(cursor: nil)
            workouts = page.workouts
            workoutsCursor = page.nextCursor
            workoutsState = .loaded
        } catch {
            if workouts.isEmpty { workoutsState = .failed }
        }
    }

    func loadMoreWorkouts() async {
        guard let cursor = workoutsCursor, !isLoadingWorkouts else { return }
        isLoadingWorkouts = true
        defer { isLoadingWorkouts = false }
        guard let page = try? await api.workouts(cursor: cursor) else { return }
        let known = Set(workouts.map(\.id))
        workouts += page.workouts.filter { !known.contains($0.id) }
        workoutsCursor = page.nextCursor
    }

    /// Loads routes for `query` (debounce before calling). Older searches'
    /// answers are dropped.
    func searchRoutes(_ query: String) async {
        let query = query.trimmingCharacters(in: .whitespaces)
        routesLoad += 1
        let load = routesLoad
        if routes.isEmpty && routesState != .loaded { routesState = .loading }
        if query != routesQuery { isSearching = true }
        do {
            let page = try await api.routes(cursor: nil, query: query)
            guard load == routesLoad else { return }
            routes = page.routes
            routesCursor = page.nextCursor
            routesQuery = query
            routesState = .loaded
        } catch {
            guard load == routesLoad else { return }
            if routes.isEmpty { routesState = .failed }
        }
        isSearching = false
    }

    func loadMoreRoutes() async {
        guard let cursor = routesCursor, !isLoadingRoutes else { return }
        isLoadingRoutes = true
        defer { isLoadingRoutes = false }
        let load = routesLoad
        guard let page = try? await api.routes(cursor: cursor, query: routesQuery), load == routesLoad else { return }
        let known = Set(routes.map(\.id))
        routes += page.routes.filter { !known.contains($0.id) }
        routesCursor = page.nextCursor
    }

    // MARK: Editing

    func renameWorkout(id: String, to name: String) async throws {
        let updated = try await api.renameWorkout(id: id, name: name)
        if let index = workouts.firstIndex(where: { $0.id == id }) { workouts[index] = updated }
    }

    func deleteWorkout(id: String) async throws {
        try await api.deleteWorkout(id: id)
        workouts.removeAll { $0.id == id }
    }

    func renameRoute(id: String, to name: String) async throws {
        let updated = try await api.renameRoute(id: id, name: name)
        if let index = routes.firstIndex(where: { $0.id == id }) { routes[index] = updated }
    }

    func deleteRoute(id: String) async throws {
        try await api.deleteRoute(id: id)
        routes.removeAll { $0.id == id }
    }

    // MARK: Importing

    enum ImportError: LocalizedError {
        case invalidFile
        case failed

        var errorDescription: String? {
            switch self {
            case .invalidFile: "That doesn’t look like a valid .gpx file, please try another."
            case .failed: "Could not import your route, please try again."
            }
        }
    }

    /// Uploads a .gpx file and saves it as a route (meadow-web's useImportGpxRoute).
    func importRoute(_ data: Data) async throws -> FitnessRoute {
        guard let track = GPXTrack.parse(data), let stats = track.stats, let start = track.points.first?.coordinate else {
            throw ImportError.invalidFile
        }
        do {
            let link = try await api.routeUploadURL()
            guard let url = URL(string: link.url) else { throw ImportError.failed }
            try await api.uploadToURL(data, to: url, contentType: "application/gpx+xml")
            let town = try? await api.locality(latitude: start.latitude, longitude: start.longitude)
            let isAllTrails = track.source?.lowercased().contains("alltrails") == true
            let route = try await api.createRoute(CreateRouteBody(
                name: track.name ?? "Morning run",
                workoutType: isAllTrails ? "hike" : "run",
                startNeighborhoodName: town ?? nil,
                distanceMeters: stats.distanceMeters,
                altitudeGainMeters: stats.altitudeGainMeters,
                altitudeLossMeters: stats.altitudeLossMeters,
                routeType: stats.routeType,
                localId: UUID().uuidString.lowercased(),
                uploadKey: link.uploadKey
            ))
            routes.insert(route, at: 0)
            return route
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ImportError.failed
        }
    }

    // MARK: Tracks

    /// The GPX at a signed URL, as points.
    nonisolated static func track(at urlString: String) async throws -> [CLLocationCoordinate2D] {
        guard let url = URL(string: urlString) else { return [] }
        let (data, _) = try await URLSession(configuration: .ephemeral).data(from: url)
        return GPXTrack.parse(data)?.coordinates ?? []
    }

    func reset() {
        workouts = []
        workoutsCursor = nil
        workoutsState = .idle
        routes = []
        routesCursor = nil
        routesQuery = ""
        routesState = .idle
    }
}

#if DEBUG
extension FitnessStore {
    static func preview(api: MeadowAPI, workouts: [FitnessWorkout], routes: [FitnessRoute]) -> FitnessStore {
        let store = FitnessStore(api: api)
        store.workouts = workouts
        store.workoutsState = .loaded
        store.routes = routes
        store.routesState = .loaded
        return store
    }
}
#endif
