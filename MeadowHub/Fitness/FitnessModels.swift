//
//  FitnessModels.swift
//  MeadowHub
//
//  Workouts and routes as the API sends them, and meadow-web's fitness
//  formatting (utils/fitness.ts, utils/time.ts) and GPX stats (utils/gpx.ts).
//

import CoreLocation
import Foundation

nonisolated struct FitnessWorkout: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    var name: String
    let workoutType: String
    let durationMS: Double
    let distanceMeters: Double
    let altitudeGainMeters: Double?
    let altitudeLossMeters: Double?
    let startNeighborhoodName: String?
    let createdAt: Double
}

nonisolated struct FitnessRoute: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    var name: String
    let workoutType: String
    let startNeighborhoodName: String?
    let distanceMeters: Double
    let altitudeGainMeters: Double
    let routeType: String
    let createdAt: Double
}

nonisolated struct WorkoutsPage: Decodable, Sendable {
    let nextCursor: String?
    let workouts: [FitnessWorkout]
}

nonisolated struct RoutesPage: Decodable, Sendable {
    let nextCursor: String?
    let routes: [FitnessRoute]
}

/// GET /fitness/workouts/:id/gpx
nonisolated struct WorkoutWithGpx: Decodable, Sendable {
    let url: String
    let workout: FitnessWorkout
}

/// GET /fitness/routes/:id
nonisolated struct RouteWithGpx: Decodable, Sendable {
    let gpxUrl: String
    let route: FitnessRoute
}

nonisolated struct WorkoutResponse: Decodable, Sendable { let workout: FitnessWorkout }
nonisolated struct RouteResponse: Decodable, Sendable { let route: FitnessRoute }

nonisolated struct WorkoutUpload: Decodable, Sendable {
    let status: String?
    let finishedAt: Double?
}

nonisolated struct ActiveWorkoutUploadResponse: Decodable, Sendable { let workoutUpload: WorkoutUpload? }
nonisolated struct WorkoutUploadResponse: Decodable, Sendable { let workoutUpload: WorkoutUpload }

nonisolated struct RouteUploadURLResponse: Decodable, Sendable {
    let uploadKey: String
    let url: String
}

nonisolated struct CreateRouteBody: Encodable, Sendable {
    let name: String
    let workoutType: String
    let startNeighborhoodName: String?
    let distanceMeters: Int
    let altitudeGainMeters: Int
    let altitudeLossMeters: Int
    let routeType: String
    let localId: String
    let uploadKey: String

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(workoutType, forKey: .workoutType)
        try c.encode(startNeighborhoodName, forKey: .startNeighborhoodName)
        try c.encode(distanceMeters, forKey: .distanceMeters)
        try c.encode(altitudeGainMeters, forKey: .altitudeGainMeters)
        try c.encode(altitudeLossMeters, forKey: .altitudeLossMeters)
        try c.encode(routeType, forKey: .routeType)
        try c.encode(localId, forKey: .localId)
        try c.encode(uploadKey, forKey: .uploadKey)
    }

    private enum CodingKeys: String, CodingKey {
        case name, workoutType, startNeighborhoodName, distanceMeters, altitudeGainMeters, altitudeLossMeters, routeType, localId, uploadKey
    }
}

/// GET /maps/locationComponents
nonisolated struct LocationComponentsResponse: Decodable, Sendable {
    struct Component: Decodable, Sendable {
        let longName: String
        let types: [String]
    }
    let components: [Component]
}

// MARK: Formatting

nonisolated enum FitnessFormatting {
    /// Miles to one decimal ("3.1").
    static func miles(_ meters: Double) -> String {
        let miles = (meters * 0.000621371 * 10).rounded() / 10
        return miles == miles.rounded() ? String(Int(miles)) : String(format: "%.1f", miles)
    }

    static func feet(_ meters: Double) -> String {
        String(Int((meters * 3.28084).rounded()))
    }

    /// "7:57" per mile, from the rounded miles like the web.
    static func pace(durationMS: Double, meters: Double) -> String {
        let miles = (meters * 0.000621371 * 10).rounded() / 10
        guard miles > 0 else { return "0:00" }
        let seconds = durationMS / 1000 / miles
        return "\(Int(seconds) / 60):" + String(format: "%02d", Int(seconds) % 60)
    }

    /// "24:55" or "1:02:03".
    static func duration(_ ms: Double) -> String {
        let total = Int(ms / 1000)
        let (h, m, s) = (total / 3600, total % 3600 / 60, total % 60)
        return h > 0 ? "\(h):" + String(format: "%02d:%02d", m, s) : "\(m):" + String(format: "%02d", s)
    }

    static func workoutLabel(_ type: String) -> String {
        switch type {
        case "hike": "Hiking"
        case "bike": "Biking"
        case "walk": "Walking"
        default: "Running"
        }
    }

    static func symbol(_ type: String) -> String {
        switch type {
        case "bike": "figure.outdoor.cycle"
        case "hike": "figure.hiking"
        case "walk": "figure.walk"
        default: "figure.run"
        }
    }

    static func routeLabel(_ type: String) -> String {
        switch type {
        case "loop": "Loop"
        case "outAndBack": "Out & back"
        case "pointToPoint": "Point to point"
        default: type
        }
    }

    /// "Today", "Yesterday", "Tuesday" (this week), "Feb 25th", or "Feb 25th, 2025".
    static func listDate(_ seconds: Double, now: Date = .now, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: seconds)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days == 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        if calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) {
            return date.formatted(.dateTime.weekday(.wide))
        }
        let day = calendar.component(.day, from: date)
        let monthDay = date.formatted(.dateTime.month(.abbreviated)) + " \(day)\(ordinal(day))"
        return calendar.isDate(date, equalTo: now, toGranularity: .year) ? monthDay : monthDay + ", \(calendar.component(.year, from: date))"
    }

    /// "6:07 PM, Mon April 28th, 2025" (Figma's detail line).
    static func detailDate(_ seconds: Double, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: seconds)
        let day = calendar.component(.day, from: date)
        return date.formatted(date: .omitted, time: .shortened) + ", "
            + date.formatted(.dateTime.weekday(.abbreviated)) + " "
            + date.formatted(.dateTime.month(.wide)) + " \(day)\(ordinal(day)), \(calendar.component(.year, from: date))"
    }

    static func ordinal(_ day: Int) -> String {
        if (11...13).contains(day % 100) { return "th" }
        switch day % 10 {
        case 1: return "st"
        case 2: return "nd"
        case 3: return "rd"
        default: return "th"
        }
    }

    /// "This week" (last 7 days) and "All activities", newest first.
    static func groups(_ workouts: [FitnessWorkout], now: Date = .now, calendar: Calendar = .current) -> [(title: String, items: [FitnessWorkout])] {
        let sorted = workouts.sorted { $0.createdAt > $1.createdAt }
        let isRecent = { (w: FitnessWorkout) in
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date(timeIntervalSince1970: w.createdAt)),
                                               to: calendar.startOfDay(for: now)).day ?? 0
            return days < 7
        }
        return [("This week", sorted.filter(isRecent)), ("All activities", sorted.filter { !isRecent($0) })]
            .filter { !$0.items.isEmpty }
    }
}

// MARK: GPX

nonisolated struct GPXTrack: Sendable {
    struct Point: Sendable {
        let coordinate: CLLocationCoordinate2D
        let elevation: Double?
    }

    var name: String?
    var source: String?
    var points: [Point] = []

    var coordinates: [CLLocationCoordinate2D] { points.map(\.coordinate) }

    static func parse(_ data: Data) -> GPXTrack? {
        let collector = Collector()
        let parser = XMLParser(data: data)
        parser.delegate = collector
        guard parser.parse() else { return nil }
        return collector.track
    }

    struct Stats: Equatable, Sendable {
        let distanceMeters: Int
        let altitudeGainMeters: Int
        let altitudeLossMeters: Int
        let routeType: String
    }

    /// Distance, climb and route type, like meadow-web's parseGpxStats.
    var stats: Stats? {
        guard points.count >= 2 else { return nil }
        var distance = 0.0, gain = 0.0, loss = 0.0
        for (prev, curr) in zip(points, points.dropFirst()) {
            distance += Self.meters(prev.coordinate, curr.coordinate)
            if let a = prev.elevation, let b = curr.elevation {
                if b > a { gain += b - a } else { loss += a - b }
            }
        }
        return Stats(distanceMeters: Int(distance.rounded()), altitudeGainMeters: Int(gain.rounded()),
                     altitudeLossMeters: Int(loss.rounded()), routeType: routeType(distance: distance))
    }

    private func routeType(distance: Double) -> String {
        let coords = coordinates
        if Self.meters(coords[0], coords[coords.count - 1]) > max(200, distance * 0.05) { return "pointToPoint" }
        // Out-and-back retraces the first half; a loop comes home another way.
        let half = coords.count / 2
        let first = Self.sample(Array(coords[..<half]), 64), second = Self.sample(Array(coords[half...]), 64)
        guard !first.isEmpty else { return "loop" }
        let strays = second.map { point in first.map { Self.meters(point, $0) }.min() ?? 0 }.sorted()
        return strays[strays.count / 2] < 75 ? "outAndBack" : "loop"
    }

    private static func sample(_ points: [CLLocationCoordinate2D], _ count: Int) -> [CLLocationCoordinate2D] {
        guard points.count > count else { return points }
        let step = Double(points.count - 1) / Double(count - 1)
        return (0..<count).map { points[Int((Double($0) * step).rounded())] }
    }

    static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let r = 6_371_000.0, rad = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * rad, dLon = (b.longitude - a.longitude) * rad
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.latitude * rad) * cos(b.latitude * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(sqrt(h))
    }

    private final class Collector: NSObject, XMLParserDelegate {
        var track = GPXTrack()
        private var pending: CLLocationCoordinate2D?
        private var pendingElevation: Double?
        private var text = ""
        private var path: [String] = []

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            path.append(name)
            text = ""
            if name == "trkpt" || name == "rtept",
               let lat = attributes["lat"].flatMap(Double.init), let lon = attributes["lon"].flatMap(Double.init) {
                pending = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                pendingElevation = nil
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "ele" where pending != nil: pendingElevation = Double(value)
            case "trkpt", "rtept":
                if let pending { track.points.append(Point(coordinate: pending, elevation: pendingElevation)) }
                pending = nil
            case "name" where track.name == nil && !value.isEmpty: track.name = value
            case "src" where track.source == nil && !value.isEmpty: track.source = value
            default: break
            }
            path.removeLast()
            text = ""
        }
    }
}
