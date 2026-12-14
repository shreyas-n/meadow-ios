//
//  ContactEditPage.swift
//  MeadowHub
//
//  Figma "New contact" / "Edit contact" (meadow-web's ContactForm): photo,
//  name, and numbers (Mobile and Meadow always, plus Home / Work / Burner).
//  Editing also offers delete and Save to iPhone.
//

import Contacts
import ContactsUI
import PhotosUI
import SwiftUI

struct ContactEditPage: View {
    let store: ContactsStore
    /// nil = a new contact.
    let contact: ContactItem?
    let onSaved: (ContactItem) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var form: ContactForm
    @State private var saved: ContactForm
    @State private var newPhoto: UIImage?
    @State private var isSaving = false
    @State private var error: String?

    @State private var asksPhotoSource = false
    @State private var pickingFromiPhone = false
    @State private var iPhoneItem: PhotosPickerItem?
    @State private var cropping: UIImage?
    @State private var choosingMeadowPhoto = false

    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false
    @State private var isDeleting = false
    @State private var exporting: CNMutableContact?

    @FocusState private var focused: Field?
    private enum Field: Hashable { case name, number(Int) }

    init(store: ContactsStore, contact: ContactItem?, onSaved: @escaping (ContactItem) -> Void = { _ in }) {
        self.store = store
        self.contact = contact
        self.onSaved = onSaved
        let form = contact.map(ContactForm.init) ?? ContactForm()
        _form = State(initialValue: form)
        _saved = State(initialValue: form)
    }

    private var isNew: Bool { contact == nil }
    private var hasChanges: Bool { form != saved || newPhoto != nil }
    /// The latest saved version (the list updates after a save).
    private var current: ContactItem? { contact.flatMap { store.item(id: $0.id) } ?? contact }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                photoSection
                VStack(spacing: 12) {
                    nameField
                    numbers
                    addNumber
                }
                VStack(spacing: 12) {
                    if let error { MeadowErrorText(error) }
                    if isNew || hasChanges {
                        Button("Save") { Task { await save() } }
                            .meadowStyle(.success, isLoading: isSaving)
                            .disabled(form.validationError != nil || isSaving)
                            .transition(.opacity)
                    }
                    if !isNew {
                        Button {
                            Task { await exportToiPhone() }
                        } label: {
                            Label("Save to iPhone", systemImage: "square.and.arrow.up")
                        }
                        .meadowStyle(.secondary)
                    }
                }
                .animation(.default, value: hasChanges)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .meadowPageChrome(title: isNew ? "New contact" : "Edit contact")
        .navigationBarBackButtonHidden(hasChanges && !isNew)
        .toolbar { toolbar }
        .interactiveDismissDisabled(hasChanges)
        .confirmationDialog("Pick contact photo", isPresented: $asksPhotoSource, titleVisibility: .visible) {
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
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    cropping = image
                }
            }
        }
        .navigationDestination(isPresented: $choosingMeadowPhoto) {
            ChooseMeadowPhotoPage(api: store.api, vault: store.vault, title: "Pick contact photo", cropStyle: .avatar) { cropped in
                newPhoto = cropped
                choosingMeadowPhoto = false
            }
        }
        .navigationDestination(item: $cropping) { image in
            CropWallpaperPage(image: image, style: .avatar) { cropped in
                newPhoto = cropped
                cropping = nil
            }
        }
        .alert("Are you sure?", isPresented: $isConfirmingDelete) {
            Button("Delete", role: .destructive) { Task { await delete() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you’d like to delete this contact?")
        }
        .confirmationDialog("Discard changes?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .sheet(item: $exporting) { contact in
            NewContactView(contact: contact).ignoresSafeArea()
        }
    }

    // MARK: Photo

    private var photoSection: some View {
        VStack(spacing: 12) {
            ContactPhoto(contact: current, store: store, size: 120, override: newPhoto)
            Button {
                asksPhotoSource = true
            } label: {
                Label(photoButtonTitle, systemImage: isNew && newPhoto == nil ? "plus" : "pencil")
                    .meadowFont(.footnote1)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.Meadow.textPrimary)
                    .padding(.horizontal, 20)
                    .frame(height: 40)
                    .background(Color.Meadow.neutral200, in: .capsule)
            }
            .buttonStyle(.plain)
        }
    }

    private var photoButtonTitle: String {
        if !isNew { return "Edit photo" }
        return newPhoto == nil ? "Add photo" : "Change photo"
    }

    // MARK: Fields

    private var nameField: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.fill")
                .font(.system(size: 15))
                .foregroundStyle(Color.Meadow.textPrimary)
                .frame(width: 20)
            TextField("Enter name", text: $form.name)
                .textContentType(.name)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focused, equals: .name)
                .submitLabel(.next)
                .onSubmit { focused = .number(0) }
        }
        .meadowFont(.bodyRegular)
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .background(Color.Meadow.surface, in: .rect(cornerRadius: 12))
    }

    private var numbers: some View {
        MeadowPanel {
            ForEach(Array(form.phoneNumbers.enumerated()), id: \.offset) { index, entry in
                if index > 0 { MeadowPanelDivider(leadingInset: 16) }
                numberRow(index: index, entry: entry)
            }
        }
    }

    private func numberRow(index: Int, entry: ContactItem.PhoneNumber) -> some View {
        HStack(spacing: 8) {
            typeLabel(index: index, entry: entry)
            Spacer(minLength: 8)
            TextField("Enter number", text: numberBinding(index))
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color.Meadow.textSecondary)
                .focused($focused, equals: .number(index))
                .accessibilityLabel("\(entry.type.label) number")
            deleteButton(index: index, entry: entry)
        }
        .meadowFont(.bodyRegular)
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
    }

    @ViewBuilder
    private func typeLabel(index: Int, entry: ContactItem.PhoneNumber) -> some View {
        let label = HStack(spacing: 8) {
            NumberTypeIcon(type: entry.type)
            Text(entry.type.label).foregroundStyle(Color.Meadow.textPrimary)
            if !entry.type.isPermanent {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.Meadow.textSecondary)
            }
        }
        .fixedSize()

        if entry.type.isPermanent {
            label
        } else {
            Menu {
                Picker("Number type", selection: $form.phoneNumbers[index].type) {
                    ForEach(form.availableTypes(forRow: index), id: \.self) { type in
                        Label {
                            Text(type.label)
                        } icon: {
                            Image(systemName: type.systemImage)
                        }
                        .tag(type)
                    }
                }
            } label: {
                label
            }
            .buttonStyle(.plain)
        }
    }

    /// Removes an added number; on Mobile / Meadow, clears it.
    private func deleteButton(index: Int, entry: ContactItem.PhoneNumber) -> some View {
        let enabled = !entry.type.isPermanent || !entry.number.isEmpty
        return Button {
            if entry.type.isPermanent {
                form.phoneNumbers[index].number = ""
            } else {
                form.phoneNumbers.remove(at: index)
            }
        } label: {
            Image(systemName: "trash.fill")
                .font(.system(size: 14))
                .foregroundStyle(enabled ? Color.Meadow.red : Color.Meadow.neutral300)
                .frame(width: 32, height: 44)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(entry.type.isPermanent ? "Clear \(entry.type.label) number" : "Remove \(entry.type.label) number")
    }

    /// Shows US numbers formatted while not editing them.
    private func numberBinding(_ index: Int) -> Binding<String> {
        Binding {
            guard form.phoneNumbers.indices.contains(index) else { return "" }
            let number = form.phoneNumbers[index].number
            return focused == .number(index) ? number : PhoneFormatting.display(number)
        } set: { value in
            guard form.phoneNumbers.indices.contains(index) else { return }
            form.phoneNumbers[index].number = value
        }
    }

    private var addNumber: some View {
        Button {
            if let type = form.nextAvailableType {
                form.phoneNumbers.append(.init(number: "", type: type))
                focused = .number(form.phoneNumbers.count - 1)
            }
        } label: {
            Label("Add number", systemImage: "plus")
                .meadowFont(.bodyMedium)
                .foregroundStyle(Color.Meadow.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(form.nextAvailableType == nil)
        .opacity(form.nextAvailableType == nil ? 0.4 : 1)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if isNew {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") {
                    if hasChanges { isConfirmingDiscard = true } else { dismiss() }
                }
            }
        } else {
            if hasChanges {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.left") { isConfirmingDiscard = true }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Delete contact", systemImage: "trash") { isConfirmingDelete = true }
                    .disabled(isDeleting)
            }
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") { focused = nil }
        }
    }

    // MARK: Actions

    private func save() async {
        focused = nil
        if let message = form.validationError {
            error = message
            return
        }
        isSaving = true
        error = nil
        defer { isSaving = false }
        do {
            let result = try await store.save(form, existing: current, photo: newPhoto)
            let updated = ContactForm(result)
            form = updated
            saved = updated
            newPhoto = nil
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onSaved(result)
        } catch let APIError.server(_, message) where !message.isEmpty {
            error = message
        } catch {
            self.error = "Something went wrong, please try again"
        }
    }

    private func delete() async {
        guard let contact else { return }
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await store.delete(id: contact.id)
            dismiss()
        } catch {
            self.error = "Couldn’t delete this contact, please try again"
        }
    }

    /// The system's new-contact card, filled in with the saved contact.
    private func exportToiPhone() async {
        guard let current else { return }
        let card = CNMutableContact()
        card.givenName = current.firstName
        card.familyName = current.lastName ?? ""
        card.phoneNumbers = current.phoneNumbers.map { number in
            let label: String = switch number.type {
            case .mobile: CNLabelPhoneNumberMobile
            case .home: CNLabelHome
            case .work: CNLabelWork
            case .meadow, .burner: number.type.label
            }
            return CNLabeledValue(label: label, value: CNPhoneNumber(stringValue: PhoneFormatting.display(number.number)))
        }
        if let photo = await store.photo(current) {
            card.imageData = photo.jpegData(compressionQuality: 0.9)
        }
        exporting = card
    }
}

/// The Meadow mark for Meadow numbers; SF Symbols for the rest.
struct NumberTypeIcon: View {
    let type: ContactNumberType

    var body: some View {
        Group {
            if type == .meadow {
                Image("MeadowButterfly").renderingMode(.template).resizable().scaledToFit()
            } else {
                Image(systemName: type.systemImage).resizable().scaledToFit()
            }
        }
        .frame(width: 16, height: 16)
        .foregroundStyle(Color.Meadow.textPrimary)
        .accessibilityHidden(true)
    }
}

/// CNContactViewController for a new contact, in its own navigation bar.
private struct NewContactView: UIViewControllerRepresentable {
    let contact: CNMutableContact
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = CNContactViewController(forNewContact: contact)
        controller.delegate = context.coordinator
        controller.contactStore = CNContactStore()
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, CNContactViewControllerDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }

        func contactViewController(_ viewController: CNContactViewController, didCompleteWith contact: CNContact?) {
            dismiss()
        }
    }
}
