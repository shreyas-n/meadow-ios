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
    /// Called once the photo is back in its cell (or faded out).
    let onClose: () -> Void

    @State private var currentId: String?
    @State private var export: MediaExport
    @State private var isConfirmingDelete = false
    @State private var deleteFailed = false

    // The transition, like Photos: while it runs, a copy of the photo (the
    // "hero") moves between its grid cell and where the pager shows it, and
    // the pager stays hidden underneath. The hero and the page background
    // are UIKit views animated by Core Animation, so they move at the
    // display's full rate (120Hz on ProMotion) however busy SwiftUI is.
    private enum Phase { case opening, open, dragging, closing }
    private let startId: String
    @State private var phase: Phase = .opening
    @State private var hero = PhotoHeroLayer()
    /// The controls, faded in after the photo starts moving.
    @State private var chrome: Double = 0
    @State private var pagerFrame: CGRect = .zero
    @State private var dragStart: CGRect = .zero
    @State private var isZoomed = false

    /// How many photos to decrypt ahead on each side.
    static let prefetchDistance = 3

    init(startId: String, store: PhotosStore, onClose: @escaping () -> Void) {
        self.store = store
        self.onClose = onClose
        self.startId = startId
        _currentId = State(initialValue: startId)
        _export = State(initialValue: MediaExport(vault: store.vault))
    }

    private var current: MediaItem? { currentId.flatMap(store.item(id:)) }

    var body: some View {
        ZStack {
            UIViewHost(view: hero.backdrop)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                header
                    .opacity(chrome)
                pager
                    .opacity(phase == .open ? 1 : 0)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pagerFrame = $0 }
                PhotoScrubber(items: store.items, vault: store.vault, currentId: $currentId)
                    .padding(.top, 12)
                    .opacity(chrome)
                actions
                    .opacity(chrome)
            }
            .allowsHitTesting(phase == .open || phase == .dragging)

            UIViewHost(view: hero.canvas)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .task { await open() }
        .mediaExport(export)
        .onChange(of: currentId, initial: true) { _, id in
            store.viewingId = id
            isZoomed = false
            prefetchAround()
        }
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

    // MARK: Layout

    /// Figma: back on the left, the date over the time in the middle.
    private var header: some View {
        HStack(spacing: 12) {
            Button { close() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.Meadow.neutral1000)
                    .frame(width: 40, height: 40)
                    .background(Color.Meadow.neutral200, in: .circle)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            VStack(spacing: 2) {
                Text(current.map { PhotoViewerFormatting.title($0) } ?? " ")
                    .meadowFont(.bodyRegular)
                    .foregroundStyle(Color.Meadow.neutral1000)
                Text(current.map { PhotoViewerFormatting.subtitle($0) } ?? " ")
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.neutral600)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 14)
        .frame(height: 64)
    }

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(store.items) { item in
                    PhotoViewerItem(item: item, vault: store.vault, loadsFullSize: phase != .opening) { zoomed in
                        if item.id == currentId { isZoomed = zoomed }
                    }
                    .containerRelativeFrame([.horizontal, .vertical])
                    .id(item.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentId)
        .scrollIndicators(.hidden)
        .scrollDisabled(phase != .open)
        .simultaneousGesture(dismissDrag)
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

    // MARK: Transition

    /// Where the pager shows a photo: fitted inside it.
    private func fittedRect(for image: UIImage) -> CGRect {
        let bounds = pagerFrame
        guard image.size.width > 0, image.size.height > 0, bounds.width > 0 else { return bounds }
        let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    private func open() async {
        // Wait for the first layout, so we know where the photo ends up.
        while pagerFrame.isEmpty { await Task.yield() }
        withAnimation(.easeOut(duration: 0.25).delay(0.12)) { chrome = 1 }
        guard let item = store.item(id: startId),
              let image = Self.heroImage(item, vault: store.vault),
              let start = store.cellFrames[startId], !start.isEmpty else {
            // Nothing in memory to fly in: just fade up.
            hero.animate(duration: 0.25, bounce: 0, backdrop: 1) { didOpen() }
            return
        }
        hero.show(image, at: start, corners: store.cellCorners[startId] ?? RectangleCornerRadii())
        hero.animate(duration: 0.42, bounce: 0.12, to: fittedRect(for: image),
                     corners: RectangleCornerRadii(), backdrop: 1) { didOpen() }
    }

    /// The photo has landed: show the pager, then load it full size and
    /// decrypt the neighbors.
    private func didOpen() {
        phase = .open
        hidePagerHero()
        prefetchAround()
    }

    /// The pager draws on SwiftUI's next update, so the hero stays up one
    /// more turn: overlapping for a frame is invisible, a gap would flash.
    private func hidePagerHero() {
        DispatchQueue.main.async { if phase == .open { hero.hide() } }
    }

    /// Back, or a swipe down: the photo shrinks into its cell (if it's on
    /// screen in the grid) while everything else fades away.
    private func close() {
        guard phase == .open || phase == .dragging, let current else { onClose(); return }
        let image = Self.heroImage(current, vault: store.vault)
        if let image {
            if phase == .open {
                hero.show(image, at: fittedRect(for: image), corners: RectangleCornerRadii())
            } else {
                hero.setImage(image)
            }
        }
        phase = .closing
        withAnimation(.easeOut(duration: 0.2)) { chrome = 0 }

        if let target = store.cellFrames[current.id], image != nil {
            hero.animate(duration: 0.38, bounce: 0.08, to: target,
                         corners: store.cellCorners[current.id] ?? RectangleCornerRadii(),
                         backdrop: 0) { onClose() }
        } else {
            // No cell to land in: shrink a little and fade.
            let rect = hero.frame
            hero.animate(duration: 0.3, bounce: 0,
                         to: rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1),
                         backdrop: 0, imageAlpha: 0) { onClose() }
        }
    }

    /// Photos' swipe down to close: the photo follows your finger and gets
    /// smaller, the page fades, and letting go far enough closes it.
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let t = value.translation
                if phase == .open {
                    guard !isZoomed, t.height > 0, abs(t.height) > abs(t.width) * 1.2,
                          let current, let image = Self.heroImage(current, vault: store.vault) else { return }
                    dragStart = fittedRect(for: image)
                    hero.show(image, at: dragStart, corners: RectangleCornerRadii())
                    phase = .dragging
                }
                guard phase == .dragging else { return }
                let progress = min(1, max(0, t.height) / max(1, pagerFrame.height))
                let scale = 1 - progress * 0.45
                let size = CGSize(width: dragStart.width * scale, height: dragStart.height * scale)
                hero.move(to: CGRect(x: dragStart.midX + t.width - size.width / 2,
                                     y: dragStart.midY + t.height - size.height / 2,
                                     width: size.width, height: size.height),
                          backdrop: 1 - min(1, progress * 2.2))
                chrome = Double(max(0, 1 - progress * 6))
            }
            .onEnded { value in
                guard phase == .dragging else { return }
                let flung = value.predictedEndTranslation.height - value.translation.height > 120
                if value.translation.height > 110 || flung {
                    close()
                } else {
                    withAnimation(.spring(duration: 0.3, bounce: 0.15)) { chrome = 1 }
                    hero.animate(duration: 0.3, bounce: 0.15, to: dragStart, backdrop: 1) {
                        guard phase == .dragging else { return }
                        phase = .open
                        hidePagerHero()
                    }
                }
            }
    }

    // MARK: Data

    /// Decrypts the neighbors, and loads the next page when nearing the end.
    /// What flies during the transitions: the small grid thumbnail, which
    /// animates smoothly (a 12MP original drops frames), falling back to the
    /// full photo only if that's all there is.
    static func heroImage(_ item: MediaItem, vault: MediaVault) -> UIImage? {
        vault.cachedThumbnail(item) ?? vault.cachedImage(item)
    }

    private func prefetchAround() {
        // Not while the photo's flying in: decoding neighbors then steals frames.
        guard phase != .opening else { return }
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
                onClose()
            } else {
                // Show the next one (or the previous, at the end).
                currentId = store.items[min(index, store.items.count - 1)].id
            }
        } catch {
            deleteFailed = true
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
        .onChange(of: currentId) { _, id in
            guard !isScrubbing, id != stripId else { return }
            withAnimation(.snappy) { stripId = id }
        }
        .onAppear { stripId = currentId }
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
    /// False while the photo flies in, so decoding the original doesn't
    /// compete with the animation.
    let loadsFullSize: Bool
    var onZoomChange: (Bool) -> Void = { _ in }

    @State private var thumbnail: UIImage?
    @State private var image: UIImage?

    init(item: MediaItem, vault: MediaVault, loadsFullSize: Bool, onZoomChange: @escaping (Bool) -> Void) {
        self.item = item
        self.vault = vault
        self.loadsFullSize = loadsFullSize
        self.onZoomChange = onZoomChange
        _thumbnail = State(initialValue: vault.cachedThumbnail(item))
    }
    @State private var player: AVPlayer?
    @State private var videoState: VideoState = .idle

    private enum VideoState { case idle, preparing, failed }

    var body: some View {
        ZStack {
            if item.isVideo {
                video
            } else if let image {
                ZoomableImage(image: image, onZoomChange: onZoomChange)
            } else if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.id) {
            if thumbnail == nil { thumbnail = await vault.thumbnail(item) }
        }
        .task(id: loadsFullSize ? item.id : nil) {
            guard loadsFullSize else { return }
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
    let onZoomChange: (Bool) -> Void

    func makeUIView(context: Context) -> ZoomingScrollView {
        ZoomingScrollView()
    }

    func updateUIView(_ view: ZoomingScrollView, context: Context) {
        view.image = image
        view.onZoomChange = onZoomChange
    }
}

final class ZoomingScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    var onZoomChange: (Bool) -> Void = { _ in }
    private var wasZoomed = false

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

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let zoomed = zoomScale > 1.01
        if zoomed != wasZoomed {
            wasZoomed = zoomed
            onZoomChange(zoomed)
        }
    }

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

/// The viewer's background and the photo that flies between the grid and
/// the pager. Plain UIKit views animated with UIView springs: Core Animation
/// runs those on the render server at the display's full rate, so the
/// transition stays smooth while SwiftUI lays out the pager and strip.
/// Rects are in window coordinates (SwiftUI's `.global`).
@MainActor
final class PhotoHeroLayer {
    let backdrop = UIView()
    let canvas = UIView()
    private let imageView = UIImageView()

    init() {
        backdrop.backgroundColor = UIColor(Color.Meadow.background)
        backdrop.alpha = 0
        backdrop.isUserInteractionEnabled = false
        canvas.isUserInteractionEnabled = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.isHidden = true
        canvas.addSubview(imageView)
    }

    /// Where the photo is now, mid-flight included.
    var frame: CGRect {
        let rect = imageView.layer.presentation()?.frame ?? imageView.frame
        return canvas.convert(rect, to: nil)
    }

    func show(_ image: UIImage, at rect: CGRect, corners: RectangleCornerRadii) {
        UIView.performWithoutAnimation {
            imageView.layer.removeAllAnimations()
            imageView.image = image
            imageView.frame = canvas.convert(rect, from: nil)
            setMask(for: corners)
            imageView.layer.cornerRadius = Self.radius(corners)
            imageView.alpha = 1
            imageView.isHidden = false
        }
    }

    func setImage(_ image: UIImage) { imageView.image = image }

    func hide() { imageView.isHidden = true }

    /// Follows a finger: no animation.
    func move(to rect: CGRect, backdrop alpha: CGFloat) {
        UIView.performWithoutAnimation {
            imageView.frame = canvas.convert(rect, from: nil)
            backdrop.alpha = alpha
        }
    }

    func animate(duration: TimeInterval, bounce: CGFloat, to rect: CGRect? = nil,
                 corners: RectangleCornerRadii? = nil, backdrop alpha: CGFloat,
                 imageAlpha: CGFloat = 1, completion: @escaping () -> Void) {
        // Which corners round is set up front; only the radius animates.
        if let corners { setMask(for: corners) }
        UIView.animate(springDuration: duration, bounce: bounce, initialSpringVelocity: 0,
                       delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            if let rect { self.imageView.frame = self.canvas.convert(rect, from: nil) }
            if let corners { self.imageView.layer.cornerRadius = Self.radius(corners) }
            self.imageView.alpha = imageAlpha
            self.backdrop.alpha = alpha
        } completion: { _ in
            completion()
        }
    }

    /// Grid cells round some corners by the same amount and leave the rest
    /// square, which a layer's masked corners can express.
    private func setMask(for corners: RectangleCornerRadii) {
        guard Self.radius(corners) > 0 else { return }
        var mask: CACornerMask = []
        if corners.topLeading > 0 { mask.insert(.layerMinXMinYCorner) }
        if corners.topTrailing > 0 { mask.insert(.layerMaxXMinYCorner) }
        if corners.bottomLeading > 0 { mask.insert(.layerMinXMaxYCorner) }
        if corners.bottomTrailing > 0 { mask.insert(.layerMaxXMaxYCorner) }
        imageView.layer.maskedCorners = mask
    }

    private static func radius(_ corners: RectangleCornerRadii) -> CGFloat {
        max(corners.topLeading, corners.topTrailing, corners.bottomLeading, corners.bottomTrailing)
    }
}

/// Shows a UIKit view that something else owns and animates.
private struct UIViewHost: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
