//
//  PhotosPage.swift
//  MeadowHub
//
//  meadow-web's /app/photos: "Today" and "All photos" in a 3-column grid.
//  Tap to open, or Select to pick several and save them to the iPhone,
//  share them, or delete them.
//

import SwiftUI

struct PhotosPage: View {
    let store: PhotosStore
    @Environment(OnboardingFlow.self) private var flow

    @State private var isSelecting = false
    @State private var selected: Set<String> = []
    @State private var export: MediaExport
    @State private var pendingDelete: [MediaItem]?
    @State private var isDeleting = false
    @State private var deleteFailed = false
    @State private var viewer: ViewerStart?
    @State private var gridFrame: CGRect = .zero

    private struct ViewerStart: Identifiable { let id: String }

    init(store: PhotosStore) {
        self.store = store
        _export = State(initialValue: MediaExport(vault: store.vault))
    }

    var body: some View {
        content
            .meadowPageChrome(title: title)
            .toolbar { toolbar }
            .toolbar(isSelecting ? .visible : .hidden, for: .bottomBar)
            .animation(.default, value: isSelecting)
            .task { await store.refresh() }
            .refreshable { await store.refresh() }
            .mediaExport(export) { endSelection() }
            .alert("Are you sure?", isPresented: isConfirmingDelete, presenting: pendingDelete) { items in
                Button("Delete", role: .destructive) { Task { await delete(items) } }
                Button("Cancel", role: .cancel) {}
            } message: { items in
                Text("You’re about to permanently delete \(MediaLabel.count(items)).")
            }
            .alert("Couldn’t delete", isPresented: $deleteFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check your connection and try again.")
            }
            // No system animation: the viewer animates the photo out of its cell itself.
            .fullScreenCover(item: $viewer) { start in
                PhotoViewerPage(startId: start.id, store: store) {
                    withoutAnimation {
                        store.viewingId = nil
                        viewer = nil
                    }
                }
                .presentationBackground(.clear)
            }
            .onChange(of: store.items) { _, items in
                // Drop selections that were deleted elsewhere.
                selected.formIntersection(items.map(\.id))
            }
    }

    // MARK: States

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .idle, .loading:
            PhotosLoadingView()
        case .failed:
            Text("Something went wrong and we couldn’t load your photos. Pull to try again, or contact support.")
                .meadowFont(.bodyRegular)
                .foregroundStyle(Color.Meadow.textSecondary)
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded where store.items.isEmpty:
            VStack(spacing: 16) {
                Text("You don’t have any photos yet!")
                    .meadowFont(.title3)
                Text("Any photos or videos you take on your Meadow will show up here after it’s connected to wifi and syncing.")
                    .meadowFont(.bodyRegular)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(Color.Meadow.textSecondary)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded:
            grid
        }
    }

    private var grid: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                ForEach(store.sections) { section in
                    sectionHeader(section)
                    PhotosSectionGrid(
                        items: section.items,
                        vault: store.vault,
                        isSelecting: isSelecting,
                        selected: selected,
                        tap: tap,
                        menu: { contextMenu(for: $0) },
                        hiddenId: store.viewingId,
                        // The section keeps going while more pages are coming:
                        // don't round its bottom yet.
                        isOpenEnded: section.id == store.sections.last?.id && store.hasMore,
                        onFrame: { id, frame, corners in
                            store.cellFrames[id] = frame
                            store.cellCorners[id] = corners
                        },
                        appear: { item in
                            if item.id == store.items.last?.id { Task { await store.loadMore() } }
                        }
                    )
                    .padding(.horizontal, 16)
                }
                footer
            }
            .padding(.bottom, 24)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { gridFrame = $0 }
        // Under the viewer, keep the photo it's on in view so closing lands
        // in the right cell.
        .onChange(of: store.viewingId) { _, id in
            guard let id else { return }
            let visible = gridFrame.insetBy(dx: 0, dy: 40)
            if let frame = store.cellFrames[id], visible.contains(frame) { return }
            proxy.scrollTo(id, anchor: .center)
        }
        }
    }

    private func sectionHeader(_ section: PhotosStore.Section) -> some View {
        let ids = section.items.map(\.id)
        let allSelected = !ids.isEmpty && ids.allSatisfy(selected.contains)

        return HStack {
            Text(section.title)
                .meadowFont(.bodyMedium)
                .foregroundStyle(Color.Meadow.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            // Like the web, only today's photos can be selected at once (the
            // rest of the library may not be loaded).
            if isSelecting && section.title == "Today" {
                Button(allSelected ? "Unselect" : "Select") {
                    if allSelected { selected.subtract(ids) } else { selected.formUnion(ids) }
                }
                .meadowFont(.bodyMedium)
                .foregroundStyle(allSelected ? Color.Meadow.textPrimary : Color.Meadow.neutral50)
                .frame(width: 94, height: 33)
                .background(allSelected ? Color.Meadow.neutral200 : Color.Meadow.blue, in: .capsule)
                .buttonStyle(.plain)
            }
        }
        .frame(minHeight: 33)
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var footer: some View {
        if store.loadMoreFailed {
            Button("Couldn’t load more photos. Try again") { Task { await store.retryLoadMore() } }
                .meadowStyle(.tertiary)
                .padding(16)
        } else if store.hasMore {
            ProgressView().frame(maxWidth: .infinity).padding(24)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if !store.items.isEmpty {
                Button(isSelecting ? "Done" : "Select") {
                    if isSelecting { endSelection() } else { isSelecting = true }
                }
                .fontWeight(isSelecting ? .semibold : .regular)
            }
        }

        ToolbarItem(placement: .bottomBar) {
            Button("Delete", systemImage: "trash") {
                pendingDelete = selectedItems
            }
            .disabled(selected.isEmpty || isDeleting)
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItemGroup(placement: .bottomBar) {
            Button("Share", systemImage: "square.and.arrow.up") {
                export.share(selectedItems)
            }
            .disabled(selected.isEmpty)
            Button("Save to Photos", systemImage: "square.and.arrow.down") {
                export.save(selectedItems)
            }
            .disabled(selected.isEmpty)
        }
    }

    /// Like iOS Photos: the title counts the selection.
    private var title: String {
        guard isSelecting else { return "Photos" }
        return selected.isEmpty ? "Select items" : "\(selected.count) selected"
    }

    // MARK: Actions

    private var selectedItems: [MediaItem] {
        store.items.filter { selected.contains($0.id) }
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding { pendingDelete != nil } set: { if !$0 { pendingDelete = nil } }
    }

    private func tap(_ item: MediaItem) {
        if isSelecting {
            if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
        } else {
            store.cellFrames = store.cellFrames.filter { gridFrame.intersects($0.value) }
            withoutAnimation { viewer = ViewerStart(id: item.id) }
        }
    }

    @ViewBuilder
    private func contextMenu(for item: MediaItem) -> some View {
        if !isSelecting {
            Button("Save to Photos", systemImage: "square.and.arrow.down") { export.save([item]) }
            Button("Share", systemImage: "square.and.arrow.up") { export.share([item]) }
            Button("Select", systemImage: "checkmark.circle") {
                isSelecting = true
                selected = [item.id]
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = [item] }
        }
    }

    private func endSelection() {
        isSelecting = false
        selected = []
    }

    private func delete(_ items: [MediaItem]) async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await store.delete(Set(items.map(\.id)))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            endSelection()
        } catch {
            deleteFailed = true
        }
    }
}

/// One section's grid. Its outer corners are rounded, including the corners
/// of a short first or last row (like the web's PhotosGridRow).
private struct PhotosSectionGrid<Menu: View>: View {
    let items: [MediaItem]
    let vault: MediaVault
    let isSelecting: Bool
    let selected: Set<String>
    let tap: (MediaItem) -> Void
    @ViewBuilder let menu: (MediaItem) -> Menu
    let hiddenId: String?
    let isOpenEnded: Bool
    let onFrame: (String, CGRect?, RectangleCornerRadii?) -> Void
    let appear: (MediaItem) -> Void

    static var columns: Int { 3 }
    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 2), count: columns)

    var body: some View {
        LazyVGrid(columns: gridColumns, spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                PhotoGridCell(item: item, vault: vault, isSelected: isSelecting && selected.contains(item.id))
                    .clipShape(UnevenRoundedRectangle(cornerRadii: radii(index)))
                    .opacity(item.id == hiddenId ? 0 : 1)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onFrame(item.id, $0, radii(index)) }
                    .onDisappear { onFrame(item.id, nil, nil) }
                    .id(item.id)
                    .contentShape(.rect)
                    .onTapGesture { tap(item) }
                    .contextMenu { menu(item) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAddTraits(isSelecting && selected.contains(item.id) ? .isSelected : [])
                    .onAppear { appear(item) }
            }
        }
    }

    private func radii(_ index: Int) -> RectangleCornerRadii {
        Self.radii(index: index, count: items.count, openEnded: isOpenEnded)
    }

    static func radii(index: Int, count: Int, openEnded: Bool, radius: CGFloat = 16) -> RectangleCornerRadii {
        var r = PhotoGridCorners.corners(index: index, count: count, columns: columns)
        if openEnded {
            r.bottomLeading = false
            r.bottomTrailing = false
        }
        return RectangleCornerRadii(
            topLeading: r.topLeading ? radius : 0,
            bottomLeading: r.bottomLeading ? radius : 0,
            bottomTrailing: r.bottomTrailing ? radius : 0,
            topTrailing: r.topTrailing ? radius : 0
        )
    }
}

/// Which corners of a grid cell are on the outside of the section.
nonisolated enum PhotoGridCorners {
    struct Corners: Equatable {
        var topLeading = false
        var topTrailing = false
        var bottomLeading = false
        var bottomTrailing = false
    }

    static func corners(index: Int, count: Int, columns: Int) -> Corners {
        let row = index / columns, column = index % columns
        let lastRow = (count - 1) / columns
        let lastRowIsShort = count % columns != 0
        var corners = Corners()
        corners.topLeading = index == 0
        corners.topTrailing = row == 0 && (column == columns - 1 || index == count - 1)
        corners.bottomLeading = row == lastRow && column == 0
        corners.bottomTrailing = index == count - 1
            || (lastRowIsShort && row == lastRow - 1 && column == columns - 1)
        return corners
    }
}

private struct PhotoGridCell: View {
    let item: MediaItem
    let vault: MediaVault
    let isSelected: Bool

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { MediaThumbnail(item: item, vault: vault) }
            .overlay(alignment: .bottomTrailing) {
                if item.isVideo, let ms = item.videoDurationMS {
                    Text(PhotoFormatting.duration(ms))
                        .meadowFont(.bodyRegular)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)
                }
            }
            .overlay {
                if isSelected {
                    Color.black.opacity(0.5)
                        .overlay {
                            Image(systemName: "checkmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(Color.Meadow.blue, in: .circle)
                                .overlay(Circle().stroke(.white, lineWidth: 1))
                        }
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: isSelected)
            .clipped()
            .accessibilityLabel(PhotoFormatting.accessibilityLabel(item))
    }
}

/// "Epic photos incoming..." with the Meadow butterfly, while the first page loads.
private struct PhotosLoadingView: View {
    var body: some View {
        VStack(spacing: 24) {
            Image("MeadowButterfly")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 60)
            Text("Epic photos incoming…")
                .meadowFont(.title3)
        }
        .foregroundStyle(Color.Meadow.textSecondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum PhotoFormatting {
    /// "0:42", "1:03:10".
    static func duration(_ ms: Double) -> String {
        let seconds = Int((ms / 1000).rounded())
        let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(seconds).formatted(.time(pattern: pattern))
    }

    static func accessibilityLabel(_ item: MediaItem) -> String {
        let date = Date(timeIntervalSince1970: item.createdAt).formatted(date: .abbreviated, time: .shortened)
        return item.isVideo ? "Video, \(date)" : "Photo, \(date)"
    }
}

/// Runs a state change with no animation (presenting the viewer's cover, which
/// animates itself).
func withoutAnimation(_ body: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, body)
}
