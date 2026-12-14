//
//  WallpaperPage.swift
//  MeadowHub
//
//  meadow-web's /app/device/wallpaper (Figma "Edit wallpaper", "Pick photo",
//  "Choose image", "Crop image"). Photos from the iPhone or the Meadow are
//  cropped square, uploaded as a wallpaper photo and set on the device.
//

import PhotosUI
import SwiftUI

@Observable
final class WallpaperStore {
    /// What the Meadow shows: a photo, or the blank (white) wallpaper.
    enum Mode: Equatable {
        case blank
        case photo(mediaId: String)
    }

    private(set) var saved: Mode
    var mode: Mode
    private(set) var image: UIImage?
    private(set) var isDark = false
    private(set) var isSaving = false
    private(set) var error: String?
    private(set) var didSave = false

    let device: DeviceProfile
    let api: MeadowAPI
    let vault: MediaVault

    init(device: DeviceProfile, api: MeadowAPI, vault: MediaVault) {
        self.device = device
        self.api = api
        self.vault = vault
        let initial: Mode = device.wallpaperMediaItemId.map { .photo(mediaId: $0) } ?? .blank
        saved = initial
        mode = initial
    }

    var hasChanges: Bool { mode != saved }

    func loadCurrent() async {
        guard case .photo(let mediaId) = saved, image == nil,
              let item = try? await api.mediaInfo(mediaId: mediaId),
              let image = await vault.photo(item)
        else { return }
        set(image)
    }

    func choose(_ mode: Mode, image: UIImage?) {
        self.mode = mode
        didSave = false
        if let image { set(image) }
    }

    func save() async {
        isSaving = true
        error = nil
        do {
            let mediaId: String? = if case .photo(let id) = mode { id } else { nil }
            try await api.updateWallpaper(deviceProfileId: device.id, mediaId: mediaId)
            saved = mode
            didSave = true
        } catch {
            self.error = error.localizedDescription
        }
        isSaving = false
    }

    /// Crops are uploaded as a new wallpaper photo, then saved straight to the Meadow.
    func saveCropped(_ image: UIImage) async throws {
        guard let jpeg = image.jpegData(compressionQuality: 0.92) else { throw APIError.decoding }
        let media = try await api.uploadWallpaperPhoto(jpeg)
        choose(.photo(mediaId: media.id), image: image)
        await save()
        if let error { throw APIError.server(status: 0, message: error) }
    }

    private func set(_ image: UIImage) {
        isDark = image.isMostlyDark
        withAnimation(.easeOut(duration: 0.25)) { self.image = image }
    }
}

struct WallpaperPage: View {
    @State private var store: WallpaperStore
    @State private var asksSource = false
    @State private var pickingFromiPhone = false
    @State private var iPhoneItem: PhotosPickerItem?
    @State private var cropping: UIImage?
    @State private var choosingMeadowPhoto = false
    @State private var isLoadingPick = false

    init(device: DeviceProfile, session: SessionStore) {
        _store = State(initialValue: WallpaperStore(device: device, api: session.api, vault: session.vault))
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            DevicePreview(wallpaper: store.mode == .blank ? nil : store.image, isDark: store.isDark, blankIsWhite: true)
                .scaleEffect(1.65)
                .frame(width: 165 * 1.65, height: 180 * 1.65)

            HStack(spacing: 8) {
                WallpaperChip(title: "Pick photo", systemImage: "photo.on.rectangle", isLoading: isLoadingPick) {
                    asksSource = true
                }
                WallpaperChip(title: "Blank", systemImage: "paintbrush.pointed.fill") {
                    store.choose(.blank, image: nil)
                }
            }
            Spacer(minLength: 0)

            if let error = store.error { MeadowErrorText(error) }
            Button(store.didSave && !store.hasChanges ? "Saved" : "Save wallpaper") { Task { await store.save() } }
                .meadowStyle(.success, isLoading: store.isSaving)
                .disabled(!store.hasChanges)
        }
        .padding(16)
        .meadowPageChrome(title: "Edit wallpaper")
        .task { await store.loadCurrent() }
        .confirmationDialog("Pick photo", isPresented: $asksSource, titleVisibility: .visible) {
            Button("iPhone photos") { pickingFromiPhone = true }
            Button("Meadow photos") { choosingMeadowPhoto = true }
        } message: {
            Text("Would you like to select photos from your iPhone or your Meadow?")
        }
        .photosPicker(isPresented: $pickingFromiPhone, selection: $iPhoneItem, matching: .images)
        .onChange(of: iPhoneItem) { _, item in
            guard let item else { return }
            iPhoneItem = nil
            Task {
                isLoadingPick = true
                defer { isLoadingPick = false }
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    cropping = image
                }
            }
        }
        .navigationDestination(isPresented: $choosingMeadowPhoto) {
            // Saving from its crop page pops both pages back to here.
            ChooseMeadowPhotoPage(api: store.api, vault: store.vault) { cropped in
                try await store.saveCropped(cropped)
                choosingMeadowPhoto = false
            }
        }
        .navigationDestination(item: $cropping) { image in
            CropWallpaperPage(image: image) { cropped in
                try await store.saveCropped(cropped)
                cropping = nil
            }
        }
    }
}

private struct WallpaperChip: View {
    let title: String
    let systemImage: String
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isLoading { ProgressView().controlSize(.small) } else { Image(systemName: systemImage) }
                Text(title)
            }
            .meadowFont(.bodyMedium)
            .font(.system(size: 15))
            .foregroundStyle(Color.Meadow.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Color.Meadow.neutral200, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

extension UIImage: @retroactive Identifiable {
    public var id: ObjectIdentifier { ObjectIdentifier(self) }
}

// MARK: Choose a Meadow photo

/// Figma "Choose image": every photo on the Meadow, newest first.
struct ChooseMeadowPhotoPage: View {
    let api: MeadowAPI
    let vault: MediaVault
    var title = "Choose image"
    var cropStyle: CropStyle = .wallpaper
    /// Gets the cropped photo.
    let onSave: (UIImage) async throws -> Void

    @State private var cropping: UIImage?

    @State private var items: [MediaItem] = []
    @State private var cursor: String?
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var loadingItem: String?
    @State private var error: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        ScrollView {
            if items.isEmpty && !hasMore {
                Text("Any photos you take on your Meadow will show up here after it’s fully synced up")
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(40)
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(items) { item in
                    Button {
                        Task { await pick(item) }
                    } label: {
                        MediaThumbnail(item: item, vault: vault)
                            .aspectRatio(1, contentMode: .fill)
                            .overlay {
                                if loadingItem == item.id {
                                    Color.black.opacity(0.3)
                                    ProgressView().tint(.white)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(loadingItem != nil)
                    .onAppear {
                        if item.id == items.last?.id { Task { await loadMore() } }
                    }
                }
            }
            if let error { MeadowErrorText(error).padding() }
            if isLoading { ProgressView().padding(24) }
        }
        .meadowPageChrome(title: title)
        .task { if items.isEmpty { await loadMore() } }
        .navigationDestination(item: $cropping) { image in
            CropWallpaperPage(image: image, style: cropStyle, onSave: onSave)
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await api.mediaList(cursor: cursor)
            items += page.mediaItems.filter { !$0.isVideo }
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil
        } catch {
            self.error = error.localizedDescription
            hasMore = false
        }
    }

    private func pick(_ item: MediaItem) async {
        loadingItem = item.id
        defer { loadingItem = nil }
        if let image = await vault.photo(item) {
            cropping = image
        } else {
            error = "Could not load that photo, please try again"
        }
    }
}

// MARK: Crop

/// Figma "Crop image": drag and pinch the photo under the Meadow's square screen.
/// The owner pops it once `onSave` succeeds.
/// What the crop frame looks like: the Meadow's screen, or a contact's round photo.
enum CropStyle {
    case wallpaper
    case avatar
}

struct CropWallpaperPage: View {
    let image: UIImage
    var style: CropStyle = .wallpaper
    let onSave: (UIImage) async throws -> Void
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero
    @State private var isSaving = false
    @State private var error: String?

    /// The crop square's side; the photo always covers it.
    private var side: CGFloat { style == .avatar ? 300 : 280 }
    private var frameShape: AnyShape {
        style == .avatar ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 24))
    }

    var body: some View {
        VStack(spacing: 16) {
            GeometryReader { proxy in
                let size = displaySize(scale: scale * pinch)
                let current = clamped(CGSize(width: offset.width + drag.width, height: offset.height + drag.height), size: size)
                ZStack {
                    // Inside the stack (not .background) so it stops at the nav bar.
                    Color.black
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: size.width, height: size.height)
                        .offset(current)
                    // Dim everything outside the screen.
                    Rectangle()
                        .fill(.black.opacity(0.45))
                        .mask {
                            Rectangle()
                                .overlay {
                                    frameShape.frame(width: side, height: side).blendMode(.destinationOut)
                                }
                                .compositingGroup()
                        }
                        .allowsHitTesting(false)
                    frameShape
                        .stroke(.white.opacity(0.25), lineWidth: 1)
                        .frame(width: side, height: side)
                        .overlay {
                            if style == .wallpaper {
                                Text(DevicePreview.clock(.now))
                                .font(.system(size: 64, weight: .regular))
                                .foregroundStyle(.white.opacity(0.9))
                                .shadow(color: .black.opacity(0.3), radius: 6)
                            }
                        }
                        .allowsHitTesting(false)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(.rect)
                .clipped()
                .gesture(
                    DragGesture()
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            offset = clamped(CGSize(width: offset.width + value.translation.width,
                                                    height: offset.height + value.translation.height),
                                             size: displaySize(scale: scale))
                        }
                        .simultaneously(with: MagnifyGesture()
                            .updating($pinch) { value, state, _ in state = value.magnification }
                            .onEnded { value in
                                scale = min(max(1, scale * value.magnification), 5)
                                offset = clamped(offset, size: displaySize(scale: scale))
                            })
                )
            }
            .frame(height: 360)

            Label("Move and scale", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                .meadowFont(.bodyRegular)
                .foregroundStyle(Color.Meadow.textSecondary)

            Spacer()

            if let error { MeadowErrorText(error).padding(.horizontal, 16) }
            Button(style == .avatar ? "Save" : "Save wallpaper") { Task { await save() } }
                .meadowStyle(.success, isLoading: isSaving)
                .padding(.horizontal, 16)
        }
        .padding(.bottom, 16)
        .meadowPageChrome(title: "Crop image")
    }

    /// The photo's on-screen size at `scale` (1 = just covers the square).
    private func displaySize(scale: CGFloat) -> CGSize {
        let base = side / min(image.size.width, image.size.height)
        return CGSize(width: image.size.width * base * scale, height: image.size.height * base * scale)
    }

    private func clamped(_ offset: CGSize, size: CGSize) -> CGSize {
        let maxX = max(0, (size.width - side) / 2)
        let maxY = max(0, (size.height - side) / 2)
        return CGSize(width: min(max(offset.width, -maxX), maxX), height: min(max(offset.height, -maxY), maxY))
    }

    private func save() async {
        isSaving = true
        error = nil
        do {
            try await onSave(Self.crop(image, side: side, displaySize: displaySize(scale: scale), offset: offset))
        } catch {
            self.error = error.localizedDescription
        }
        isSaving = false
    }

    /// The square under the crop frame, at most 1024px.
    static func crop(_ image: UIImage, side: CGFloat, displaySize: CGSize, offset: CGSize) -> UIImage {
        let pointsPerPixel = displaySize.width / image.size.width
        let sidePoints = side / pointsPerPixel
        let origin = CGPoint(
            x: ((displaySize.width - side) / 2 - offset.width) / pointsPerPixel,
            y: ((displaySize.height - side) / 2 - offset.height) / pointsPerPixel
        )
        let output = min(1024, sidePoints * image.scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderScale = output / sidePoints
        return UIGraphicsImageRenderer(size: CGSize(width: output, height: output), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: output, height: output))
            image.draw(in: CGRect(
                x: -origin.x * renderScale, y: -origin.y * renderScale,
                width: image.size.width * renderScale, height: image.size.height * renderScale
            ))
        }
    }
}
