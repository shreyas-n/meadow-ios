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

    @State private var currentId: String?
    @State private var export: MediaExport
    @State private var isConfirmingDelete = false
    @State private var deleteFailed = false

    /// How many photos to decrypt ahead on each side.
    static let prefetchDistance = 3

    init(startId: String, store: PhotosStore) {
        self.store = store
        _currentId = State(initialValue: startId)
        _export = State(initialValue: MediaExport(vault: store.vault))
    }

    private var current: MediaItem? { currentId.flatMap(store.item(id:)) }

    var body: some View {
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
        .meadowPageChrome(title: current.map { PhotoViewerFormatting.title($0) } ?? "")
        .navigationSubtitle(current.map { PhotoViewerFormatting.subtitle($0) } ?? "")
        .toolbar { toolbar }
        .mediaExport(export)
        .onChange(of: currentId, initial: true) { _, _ in prefetchAround() }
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

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .bottomBar) {
            Button("Share", systemImage: "square.and.arrow.up") {
                if let current { export.share([current]) }
            }
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Button("Save to Photos", systemImage: "square.and.arrow.down") {
                if let current { export.save([current]) }
            }
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Button("Delete", systemImage: "trash") { isConfirmingDelete = true }
        }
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

/// One page: a zoomable photo, or a video that plays once it's decrypted.
private struct PhotoViewerItem: View {
    let item: MediaItem
    let vault: MediaVault

    @State private var thumbnail: UIImage?
    @State private var image: UIImage?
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
    /// "Dec 14, 2026" (like the web's detail header).
    static func title(_ item: MediaItem) -> String {
        Date(timeIntervalSince1970: item.createdAt).formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "10:42 AM".
    static func subtitle(_ item: MediaItem) -> String {
        Date(timeIntervalSince1970: item.createdAt).formatted(date: .omitted, time: .shortened)
    }
}
