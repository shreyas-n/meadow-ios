//
//  RecentCards.swift
//  MeadowHub
//
//  The cards in Home's "Recent" carousel (Figma "Root - New Content";
//  meadow-web components/app/recents/*).
//

import MapKit
import SwiftUI

/// A decrypted thumbnail, or a neutral square while it loads.
struct MediaThumbnail: View {
    let item: MediaItem
    let vault: MediaVault

    @State private var image: UIImage?

    init(item: MediaItem, vault: MediaVault) {
        self.item = item
        self.vault = vault
        _image = State(initialValue: vault.cachedThumbnail(item))
    }

    var body: some View {
        Color.Meadow.neutral200
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: item.id) {
                image = await vault.thumbnail(item)
            }
    }
}

/// Title row shared by every card: icon, name, chevron, then the date line.
private struct RecentCardHeader<Icon: View>: View {
    let title: String
    let caption: String
    @ViewBuilder var icon: Icon

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                icon.frame(width: 20, height: 20)
                Text(title)
                    .meadowFont(.title2)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 17, weight: .semibold))
            }
            Text(caption)
                .meadowFont(.footnote1)
                .lineLimit(1)
        }
        .foregroundStyle(Color.Meadow.neutral50)
    }
}

// MARK: Photos

struct RecentPhotosCard: View {
    let photos: [MediaItem]
    let vault: MediaVault
    let onSave: () -> Void

    @State private var fullImage: UIImage?

    private var cover: MediaItem { photos[0] }

    var body: some View {
        ZStack {
            // Blurred thumbnail first, then the full photo fades in over it.
            MediaThumbnail(item: cover, vault: vault)
                .blur(radius: 4)
            if let fullImage {
                Color.clear
                    .overlay { Image(uiImage: fullImage).resizable().scaledToFill() }
                    .clipped()
                    .transition(.opacity)
            }

            VStack(spacing: 0) {
                RecentCardHeader(title: "Photos", caption: HomeFormatting.timestamp(cover.createdAt)) {
                    Image("IconPhotosSmall")
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 49)
                .background(LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom))

                Spacer(minLength: 0)

                Button(action: onSave) {
                    HStack(spacing: 8) {
                        Text("Save \(HomeFormatting.pluralize(photos.count, "photo", "photos"))")
                            .meadowFont(.bodyMedium)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundStyle(Color.Meadow.neutral900)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(.white.opacity(0.8), in: .rect(cornerRadius: 20))
                    .contentShape(.rect(cornerRadius: 20))
                }
                .buttonStyle(.plain)
                .padding(8)
                .background(LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .bottom, endPoint: .top))
            }
        }
        .task(id: cover.id) {
            guard !cover.isVideo else { return }
            let image = await vault.photo(cover)
            withAnimation(.easeOut(duration: 0.3)) { fullImage = image }
        }
    }
}

// MARK: Workout

struct RecentWorkoutCard: View {
    let workout: Workout
    let api: MeadowAPI

    @State private var route: [CLLocationCoordinate2D] = []
    @State private var position: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 34.0522, longitude: -118.2437),
        span: MKCoordinateSpan(latitudeDelta: 0.6, longitudeDelta: 0.6)
    ))
    @State private var isRouteLoaded = false

    var body: some View {
        ZStack(alignment: .top) {
            Map(position: $position, interactionModes: []) {
                if route.count > 1 {
                    MapPolyline(coordinates: route)
                        .stroke(Color.Meadow.blue, lineWidth: 3)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .allowsHitTesting(false)
            .blur(radius: isRouteLoaded ? 0 : 4)

            RecentCardHeader(
                title: workout.name,
                caption: "\(HomeFormatting.timestamp(workout.createdAt)) — \(HomeFormatting.miles(workout.distanceMeters))mi"
            ) {
                Image("IconFitnessSmall")
            }
            .padding(16)
            .frame(height: 160, alignment: .top)
            .background(LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom))
        }
        .task(id: workout.id) {
            guard let points = try? await WorkoutRoute.load(workoutId: workout.id, api: api), points.count > 1 else { return }
            route = points
            position = .rect(Self.fittedRect(points))
            withAnimation(.easeOut(duration: 0.2)) { isRouteLoaded = true }
        }
    }

    /// The route's bounds with room for the header on top (like the web's fitBounds padding).
    private static func fittedRect(_ points: [CLLocationCoordinate2D]) -> MKMapRect {
        let rect = MKPolyline(coordinates: points, count: points.count).boundingMapRect
        let side = max(rect.width, rect.height, 500)
        let padded = MKMapRect(
            x: rect.midX - side * 0.6,
            y: rect.midY - side * 0.75,
            width: side * 1.2,
            height: side * 1.35
        )
        return padded
    }
}

// MARK: Note

struct RecentNoteCard: View {
    let note: Note
    let name: String
    let preview: String?

    var body: some View {
        VStack(spacing: 0) {
            RecentCardHeader(title: name, caption: HomeFormatting.timestamp(note.updatedAt)) {
                if note.isAudio {
                    Image(systemName: "mic.fill").font(.system(size: 18))
                } else {
                    Image("IconNotesSmall")
                }
            }
            .padding(16)
            .background(Color.Meadow.orangeDark)

            Group {
                if note.isAudio {
                    NoteWaveform()
                } else {
                    Text(preview.flatMap { $0.isEmpty ? nil : $0 } ?? "Empty note")
                        .meadowFont(.footnote1)
                        .foregroundStyle(Color.Meadow.neutral600)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.Meadow.neutral50)
            .clipped()
        }
    }
}

/// The web's placeholder waveform for audio notes.
private struct NoteWaveform: View {
    private static let samples: [Double] = [
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0.5, 0.3, 0.6, 0.5, 0.3, 0.6, 1, 0.6, 0.5, 0.3,
        0.35, 0.55, 0.8, 1, 0.85, 0.65, 0.45, 0.3, 0, 0, 0, 0, 0.35, 0.55, 0.65, 0.45,
        0, 0, 0, 0, 0.4, 0.6, 0.85, 0.95, 0.9, 0.7, 0.5, 0, 0, 0, 0, 0.5, 0.7, 0.55,
        0.4, 0, 0, 0, 0, 0, 0,
    ]

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(Self.samples.indices, id: \.self) { index in
                    Capsule()
                        .frame(width: 3, height: max(6, Self.samples[index] * proxy.size.height * 0.5))
                }
            }
            .foregroundStyle(Color.Meadow.orangeDark)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .mask(LinearGradient(
                stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                        .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                startPoint: .leading, endPoint: .trailing
            ))
        }
    }
}

// MARK: Empty and loading

struct RecentEmptyCard: View {
    let icon: String
    let caption: String

    var body: some View {
        VStack(spacing: 24) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 80)
                .foregroundStyle(Color.Meadow.neutral400)
            Text(caption)
                .meadowFont(.title3)
                .foregroundStyle(Color.Meadow.neutral600)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.Meadow.neutral200)
    }
}

struct RecentLoadingCard: View {
    @State private var dim = false

    var body: some View {
        Color.Meadow.neutral100Pressed
            .opacity(dim ? 0.5 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever()) { dim = true }
            }
    }
}
