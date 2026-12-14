//
//  ContactsListPage.swift
//  MeadowHub
//
//  meadow-web's /app/contacts (Figma "Contacts"): everyone on the Meadow in
//  its order, 6 to a page on the device. Add a contact, open one to edit,
//  or drag them into a new order.
//

import SwiftUI
import UniformTypeIdentifiers

struct ContactsListPage: View {
    let store: ContactsStore
    @Environment(OnboardingFlow.self) private var flow

    @State private var isAdding = false
    @State private var toast: String?

    @State private var isReordering = false
    @State private var order: [ContactItem] = []
    @State private var dragging: ContactItem?
    @State private var isPreparingReorder = false
    @State private var isSavingOrder = false
    @State private var orderError: String?

    /// The Meadow shows contacts 6 to a page.
    static let pageSize = 6
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 16), count: 3)

    var body: some View {
        content
            .meadowPageChrome(title: isReordering ? "Edit contact order" : "Contacts")
            .navigationBarBackButtonHidden(isReordering)
            .toolbar { toolbar }
            .task { await store.refresh() }
            .refreshable { if !isReordering { await store.refresh() } }
            .sheet(isPresented: $isAdding) {
                NavigationStack {
                    ContactEditPage(store: store, contact: nil) { saved in
                        isAdding = false
                        showToast("Added \(saved.firstName)!")
                    }
                }
            }
            .overlay { if let toast { ContactToast(text: toast) } }
            .animation(.easeOut(duration: 0.2), value: toast)
            .alert("Couldn’t save order", isPresented: Binding { orderError != nil } set: { if !$0 { orderError = nil } }) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(orderError ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            Text("Could not load your contacts, please try again")
                .meadowFont(.bodyRegular)
                .foregroundStyle(Color.Meadow.textSecondary)
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded where store.items.isEmpty:
            VStack(spacing: 24) {
                Image("MeadowButterfly")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 52, height: 52)
                    .foregroundStyle(Color.Meadow.neutral600)
                Text("You don’t have any contacts yet!")
                    .meadowFont(.bodyRegular)
                    .foregroundStyle(Color.Meadow.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded:
            ScrollView {
                if isReordering { reorderGrid } else { list }
            }
        }
    }

    // MARK: List

    private var list: some View {
        VStack(spacing: 24) {
            Button {
                Task { await startReordering() }
            } label: {
                HStack(spacing: 8) {
                    if isPreparingReorder {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    Text("Edit contact order")
                }
                .meadowFont(.bodyMedium)
                .foregroundStyle(Color.Meadow.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Color.Meadow.neutral200, in: .rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(isPreparingReorder || store.items.count < 2)

            LazyVGrid(columns: columns, spacing: 24) {
                ForEach(store.items) { contact in
                    Button {
                        flow.push(.contact(id: contact.id))
                    } label: {
                        ContactTile(contact: contact, store: store)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if contact.id == store.items.last?.id { Task { await store.loadMore() } }
                    }
                }
            }

            if store.loadMoreFailed {
                Button("Couldn’t load more contacts. Try again") { Task { await store.retryLoadMore() } }
                    .meadowStyle(.tertiary)
            } else if store.hasMore {
                ProgressView()
            }
        }
        .padding(16)
    }

    // MARK: Reordering

    private var reorderGrid: some View {
        VStack(spacing: 24) {
            ForEach(Array(stride(from: 0, to: order.count, by: Self.pageSize)), id: \.self) { start in
                VStack(spacing: 24) {
                    PageSeparator(title: "Page \(start / Self.pageSize + 1)")
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(order[start..<min(start + Self.pageSize, order.count)]) { contact in
                            ContactTile(contact: contact, store: store, showsGrip: true)
                                .onDrag {
                                    dragging = contact
                                    return NSItemProvider(object: contact.id as NSString)
                                } preview: {
                                    ContactPhoto(contact: contact, store: store, size: 80)
                                }
                                .onDrop(of: [.text], delegate: ReorderDropDelegate(target: contact, order: $order, dragging: $dragging))
                        }
                    }
                }
            }
        }
        .padding(16)
        .animation(.default, value: order)
        // Ends the drag wherever it's dropped (including on its own spot).
        .onDrop(of: [.text], isTargeted: nil) { _ in
            dragging = nil
            return true
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if isReordering {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel", systemImage: "chevron.left") {
                    isReordering = false
                    dragging = nil
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await saveOrder() }
                } label: {
                    Group {
                        if isSavingOrder { ProgressView().tint(.white) } else { Image(systemName: "checkmark") }
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.Meadow.neutral50)
                    .frame(width: 40, height: 40)
                    .background(Color.Meadow.green, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save order")
                .disabled(isSavingOrder)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New contact", systemImage: "person.badge.plus") { isAdding = true }
            }
        }
    }

    private func startReordering() async {
        isPreparingReorder = true
        defer { isPreparingReorder = false }
        do {
            try await store.loadAll()
            order = store.items
            isReordering = true
        } catch {
            orderError = "Could not load all your contacts, please try again"
        }
    }

    private func saveOrder() async {
        isSavingOrder = true
        defer { isSavingOrder = false }
        do {
            if order != store.items { try await store.saveOrder(order) }
            isReordering = false
            dragging = nil
        } catch {
            orderError = "Please try again"
        }
    }

    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if toast == text { toast = nil }
        }
    }
}

/// Moves the dragged contact to wherever it's hovering.
private struct ReorderDropDelegate: DropDelegate {
    let target: ContactItem
    @Binding var order: [ContactItem]
    @Binding var dragging: ContactItem?

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target,
              let from = order.firstIndex(of: dragging),
              let to = order.firstIndex(of: target)
        else { return }
        order.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }


    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

/// "—— Page 1 ——"
private struct PageSeparator: View {
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            line
            Text(title)
                .meadowFont(.footnote1)
                .foregroundStyle(Color.Meadow.textSecondary)
                .fixedSize()
            line
        }
        .padding(.horizontal, 16)
    }

    private var line: some View {
        Rectangle().fill(Color.Meadow.neutral300).frame(height: 1)
    }
}

/// A contact in the grid: photo (or initials) and first name.
private struct ContactTile: View {
    let contact: ContactItem
    let store: ContactsStore
    var showsGrip = false

    var body: some View {
        VStack(spacing: 8) {
            ContactPhoto(contact: contact, store: store, size: 80)
                .overlay {
                    if showsGrip {
                        Circle().fill(.black.opacity(0.25))
                        Image(systemName: "circle.grid.3x3.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
            Text(contact.name)
                .meadowFont(.footnote1)
                .foregroundStyle(Color.Meadow.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(contact.name)
    }
}

/// A contact's round photo, or their initials on their color.
struct ContactPhoto: View {
    let contact: ContactItem?
    let store: ContactsStore
    let size: CGFloat
    /// Shown instead of the saved photo (a newly picked one).
    var override: UIImage?

    @State private var photo: UIImage?

    var body: some View {
        Circle()
            .fill(fill)
            .overlay {
                if let image = override ?? photo {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let contact, contact.mediaStorageKey == nil {
                    Text(contact.initials)
                        .font(.system(size: size * 0.36, weight: .medium))
                        .foregroundStyle(Color.Meadow.neutral50)
                }
            }
            .frame(width: size, height: size)
            .clipShape(.circle)
            .task(id: contact?.mediaStorageKey) {
                guard let contact else { return }
                photo = store.cachedPhoto(contact)
                if photo == nil { photo = await store.photo(contact) }
            }
            .accessibilityHidden(true)
    }

    private var fill: Color {
        guard let contact, contact.mediaStorageKey == nil, override == nil else { return Color.Meadow.neutral200 }
        return contact.favoriteColor.flatMap { Color(cssHex: $0) } ?? Color.Meadow.neutral600
    }
}

/// "Added Daniel!" over a dimmed screen.
private struct ContactToast: View {
    let text: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark").font(.system(size: 40, weight: .semibold))
            Text(text).meadowFont(.title2)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.55))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .transition(.opacity)
        .accessibilityAddTraits(.isStaticText)
    }
}
