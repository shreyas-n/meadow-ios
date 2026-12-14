//
//  WorkoutRoute.swift
//  MeadowHub
//
//  Loads a workout's GPX track for the Recent card's map.
//

import CoreLocation
import Foundation

nonisolated enum WorkoutRoute {
    /// GET /fitness/workouts/:id/gpx gives a signed URL to the .gpx file.
    static func load(workoutId: String, api: MeadowAPI) async throws -> [CLLocationCoordinate2D] {
        let response = try await api.workoutGpx(workoutId: workoutId)
        guard let url = URL(string: response.url) else { return [] }
        let (data, _) = try await URLSession(configuration: .ephemeral).data(from: url)
        return parse(data)
    }

    /// Every <trkpt lat="…" lon="…"> in order.
    static func parse(_ data: Data) -> [CLLocationCoordinate2D] {
        let delegate = TrackPointCollector()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.points
    }

    private final class TrackPointCollector: NSObject, XMLParserDelegate {
        var points: [CLLocationCoordinate2D] = []

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes: [String: String] = [:]
        ) {
            guard elementName == "trkpt",
                  let lat = attributes["lat"].flatMap(Double.init),
                  let lon = attributes["lon"].flatMap(Double.init)
            else { return }
            points.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
    }
}
