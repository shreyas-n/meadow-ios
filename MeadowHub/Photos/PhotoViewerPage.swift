//
//  PhotoViewerPage.swift
//  MeadowHub
//
//  meadow-web's PhotoDetailPopup as a pushed page: swipe through the library,
//  pinch or double-tap to zoom, play videos, and share / save / delete.
//  Photos a few places to either side are decrypted ahead of time.
//

import AVKit
import SwiftUI

struct PhotoViewerPage: View {
    let store: PhotosStore
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.dismiss) private var dismiss

    private let startId: String
    @State private var currentId: String?
    @State private var export: MediaExport
    @State private var isConfirmingDelete = false
    @State private var deleteFailed = false

    /// How many photos to decrypt ahead on each side.
    static let prefetchDistance = 3

    init(startId: String, store: PhotosStore) {
        self.store = store
        self.startId = startId
        _currentId = State(initialValue: startId)
        _export = State(initialValue: MediaExport(vault: store.vault))
    }

    private var current: MediaItem? { currentId.flatMap(store.item(id:)) }

    var body: some View {
        VStack(spacing: 0) {
            pager
            PhotoScrubber(items: store.items, vault: store.vault, currentId: $currentId)
                .padding(.top, 12)
            actions
        }
        .meadowPageChrome(title: current.map { PhotoViewerFormatting.title($0) } ?? "")
        .navigationSubtitle(current.map { PhotoViewerFormatting.subtitle($0) } ?? "")
        .modifier(ZoomFromGrid(sourceId: currentId ?? startId, namespace: store.zoomNamespace))
        .mediaExport(export)
        .onChange(of: currentId, initial: true) { _, id in
            store.viewingId = id
            prefetchAround()
        }
        .onDisappear { store.viewingId = nil }
        .alert("Are you sure?", isPresented: $isConfirmingDelete, presenting: current) { item in
            Button("Delete", role: .destructive) { Task { await delete(item) } }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("You’re about to permanently delete this \(item.isVideo ? "video" : "photo").")
        }
        .alert("Couldn’t delete", isPresented: $deleteFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your connection and try again.")
        }
    }

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(store.items) { item in
                    PhotoViewerItem(item: item, vault: store.vault)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .id(item.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentId)
        .scrollIndicators(.hidden)
    }

    /// Figma: delete on the left, share on the right (save sits beside share).
    private var actions: some View {
        HStack(spacing: 12) {
            circleButton("Delete", icon: "trash.fill", fill: Color.Meadow.neutral200, tint: Color.Meadow.neutral900) {
                isConfirmingDelete = true
            }
            Spacer()
            circleButton("Save to Photos", icon: "arrow.down.to.line", fill: Color.Meadow.neutral200, tint: Color.Meadow.neutral900) {
                if let current { export.save([current]) }
            }
            circleButton("Share", icon: "square.and.arrow.up", fill: Color.Meadow.blue, tint: Color.Meadow.neutral50) {
                if let current { export.share([current]) }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 64)
    }

    private func circleButton(_ label: String, icon: String, fill: Color, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(fill, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .disabled(current == nil)
    }

    /// Decrypts the neighbors, and loads the next page when nearing the end.
    private func prefetchAround() {
        guard let currentId, let index = store.items.firstIndex(where: { $0.id == currentId }) else { return }
        let range = max(0, index - Self.prefetchDistance)...min(store.items.count - 1, index + Self.prefetchDistance)
        // Nearest first.
        let neighbors = range.filter { $0 != index }.sorted { abs($0 - index) < abs($1 - index) }.map { store.items[$0] }
        let vault = store.vault
        Task { await vault.prefetch(neighbors) }
        if index >= store.items.count - Self.prefetchDistance - 1 {
            Task { await store.loadMore() }
        }
    }

    private func delete(_ item: MediaItem) async {
        let items = store.items
        let index = items.firstIndex(of: item) ?? 0
        do {
            try await store.delete([item.id])
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if store.items.isEmpty {
                dismiss()
            } else {
                // Show the next one (or the previous, at the end).
                currentId = store.items[min(index, store.items.count - 1)].id
            }
        } catch {
            deleteFailed = true
        }
    }
}

/// Opens by zooming out of the grid cell, and like Photos, swipe down (or
/// pinch) to shrink it back into the photo you're on.
private struct ZoomFromGrid: ViewModifier {
    let sourceId: String
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace {
            content.navigationTransition(.zoom(sourceID: sourceId, in: namespace))
        } else {
            content
        }
    }
}

/// The strip of thumbnails under the photo (Figma "Multiple photos state"):
/// the current one is bigger and centered; tap or drag along it to move.
private struct PhotoScrubber: View {
    let items: [MediaItem]
    let vault: MediaVault
    @Binding var currentId: String?

    @State private var stripId: String?
    @State private var isScrubbing = false
    @State private var width: CGFloat = 0

    private static let size: CGFloat = 48
    private static let currentSize: CGFloat = 64

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(items) { item in
                    let isCurrent = item.id == currentId
                    Button {
                        currentId = item.id
                    } label: {
                        MediaThumbnail(item: item, vault: vault)
                            .frame(width: isCurrent ? Self.currentSize : Self.size,
                                   height: isCurrent ? Self.currentSize : Self.size)
                            .clipShape(.rect(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(PhotoFormatting.accessibilityLabel(item))
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    .id(item.id)
                }
            }
            .frame(height: Self.currentSize)
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        // Lets the first and last thumbnails reach the middle.
        .contentMargins(.horizontal, max(16, (width - Self.currentSize) / 2), for: .scrollContent)
        .scrollPosition(id: $stripId, anchor: .center)
        .onScrollPhaseChange { _, phase in
            isScrubbing = phase == .interacting || phase == .decelerating
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Dragging the strip moves the photo...
        .onChange(of: stripId) { _, id in
            if isScrubbing, let id, id != currentId { currentId = id }
        }
        // ...and swiping the photo moves the strip.
        .onChange(of: currentId, initial: true) { _, id in
            guard !isScrubbing, id != stripId else { return }
            withAnimation(.snappy) { stripId = id }
        }
        .animation(.snappy(duration: 0.2), value: currentId)
        .mask {
            // Thumbnails fade out at both edges.
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 58)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 58)
            }
        }
    }
}

/// One page: a zoomable photo, or a video that plays once it's decrypted.
private struct PhotoViewerItem: View {
    let item: MediaItem
    let vault: MediaVault

    @State private var thumbnail: UIImage?
    @State private var image: UIImage?

    init(item: MediaItem, vault: MediaVault) {
        self.item = item
        self.vault = vault
        // Whatever's already decoded shows on the first frame (the zoom-in).
        let cached = vault.cachedImage(item)
        _thumbnail = State(initialValue: cached)
        _image = State(initialValue: item.isVideo ? nil : vault.cachedThumbnail(item) === cached ? nil : cached)
    }
    @State private var player: AVPlayer?
    @State private var videoState: VideoState = .idle

    private enum VideoState { case idle, preparing, failed }

    var body: some View {
        ZStack {
            if item.isVideo {
                video
            } else if let image {
                ZoomableImage(image: image)
            } else if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .overlay { ProgressView() }
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.id) {
            thumbnail = await vault.thumbnail(item)
            if !item.isVideo {
                image = await vault.photo(item)
            } else if await vault.hasOriginal(item) {
                await prepareVideo(autoplay: false)
            }
        }
        .onDisappear { player?.pause() }
    }

    @ViewBuilder
    private var video: some View {
        if let player {
            VideoPlayer(player: player)
        } else {
            Color.clear
                .overlay {
                    if let thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFit()
                    }
                }
                .overlay {
                    switch videoState {
                    case .idle:
                        Button {
                            Task { await prepareVideo(autoplay: true) }
                        } label: {
                            Image(systemName: "play.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(.white)
                                .frame(width: 72, height: 72)
                                .background(.black.opacity(0.5), in: .circle)
                        }
                        .accessibilityLabel("Play video")
                    case .preparing:
                        VStack(spacing: 12) {
                            ProgressView().tint(.white)
                            Text("Preparing video…").meadowFont(.bodyRegular).foregroundStyle(.white)
                        }
                        .padding(20)
                        .background(.black.opacity(0.5), in: .rect(cornerRadius: 16))
                    case .failed:
                        Button("Couldn’t load this video. Try again") {
                            Task { await prepareVideo(autoplay: true) }
                        }
                        .meadowStyle(.secondary)
                        .padding(24)
                    }
                }
        }
    }

    private func prepareVideo(autoplay: Bool) async {
        videoState = .preparing
        do {
            let file = try await vault.videoFile(item)
            let player = AVPlayer(url: file)
            self.player = player
            if autoplay { player.play() }
            videoState = .idle
        } catch {
            videoState = .failed
        }
    }
}

/// Pinch and double-tap zoom. At 1× it doesn't scroll, so swipes go to the pager.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> ZoomingScrollView {
        ZoomingScrollView()
    }

    func updateUIView(_ view: ZoomingScrollView, context: Context) {
        view.image = image
    }
}

final class ZoomingScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()

    var image: UIImage? {
        get { imageView.image }
        set {
            guard newValue !== imageView.image else { return }
            imageView.image = newValue
            zoomScale = 1
            setNeedsLayout()
        }
    }

    init() {
        super.init(frame: .zero)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 4
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if zoomScale == 1 {
            imageView.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @objc private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
        if zoomScale > 1 {
            setZoomScale(1, animated: true)
        } else {
            let point = recognizer.location(in: imageView)
            let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}

enum PhotoViewerFormatting {
    /// "August 13th, 2024" (Figma's header).
    static func title(_ item: MediaItem, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: item.createdAt)
        let day = calendar.component(.day, from: date)
        let month = date.formatted(.dateTime.month(.wide))
        return "\(month) \(day)\(FitnessFormatting.ordinal(day)), \(calendar.component(.year, from: date))"
    }

    /// "10:16 AM".
    static func subtitle(_ item: MediaItem) -> String {
        Date(timeIntervalSince1970: item.createdAt).formatted(date: .omitted, time: .shortened)
    }
}
