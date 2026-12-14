//
//  ContactModels.swift
//  MeadowHub
//
//  Contacts as the API sends them (names and numbers encrypted with the
//  contact's DEK), the decrypted form the app shows, and the edit form's
//  rules, from meadow-web's contacts components.
//

import Foundation

/// GET /contacts, /contacts/:id, and create / update responses.
nonisolated struct ContactJSON: Decodable, Sendable {
    struct PhoneNumber: Decodable, Sendable {
        let id: String?
        let number: String
        let numberType: String
        let position: Int?
    }

    let id: String
    let localId: String?
    let firstName: String
    let lastName: String?
    let notes: String?
    let phoneNumbers: [PhoneNumber]?
    let favorite: Bool
    let mediaStorageKey: String?
    let sortPriority: Int?
    let favoriteColor: String?
    let dek: String?
}

nonisolated struct ContactListResponse: Decodable, Sendable {
    let contacts: [ContactJSON]
    let nextCursor: String?
}

nonisolated struct ContactResponse: Decodable, Sendable {
    let contact: ContactJSON
}

nonisolated struct ContactUploadURLResponse: Decodable, Sendable {
    let objectKey: String
    let uploadURL: String
}

nonisolated struct HashedNumberResponse: Decodable, Sendable {
    let hashedNumber: String
}

/// POST /contacts and PUT /contacts/:id. Nulls are sent explicitly, so an
/// update can clear a last name.
nonisolated struct ContactBody: Encodable, Sendable {
    struct PhoneNumber: Encodable, Sendable {
        let number: String
        let numberType: String
        let position: Int
        let rawNumberHashed: String
    }

    let firstName: String
    let lastName: String?
    let localId: String?
    let notes: String?
    let favorite: Bool
    let sortPriority: Int
    let favoriteColor: String?
    let phoneNumbers: [PhoneNumber]
    /// nil on an update = keep the photo.
    let awsObjectKey: String?
    let isUpdate: Bool
    let dekData: DEKData

    private enum CodingKeys: String, CodingKey {
        case firstName, lastName, localId, notes, favorite, sortPriority, favoriteColor, phoneNumbers, awsObjectKey, dekData
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(firstName, forKey: .firstName)
        try c.encode(lastName, forKey: .lastName)
        try c.encode(localId, forKey: .localId)
        try c.encode(notes, forKey: .notes)
        try c.encode(favorite, forKey: .favorite)
        try c.encode(sortPriority, forKey: .sortPriority)
        if !isUpdate { try c.encode(favoriteColor, forKey: .favoriteColor) }
        try c.encode(phoneNumbers, forKey: .phoneNumbers)
        if isUpdate {
            try c.encodeIfPresent(awsObjectKey, forKey: .awsObjectKey)
        } else {
            try c.encode(awsObjectKey, forKey: .awsObjectKey)
        }
        try c.encode(dekData, forKey: .dekData)
    }
}

/// The API's numberType enum.
nonisolated enum ContactNumberType: String, CaseIterable, Sendable {
    case mobile = "MOBILE"
    case meadow = "MEADOW"
    case home = "HOME"
    case work = "WORK"
    case burner = "BURNER"

    init(apiValue: String) {
        self = ContactNumberType(rawValue: apiValue.uppercased()) ?? .mobile
    }

    var label: String {
        switch self {
        case .mobile: "Mobile"
        case .meadow: "Meadow"
        case .home: "Home"
        case .work: "Work"
        case .burner: "Burner"
        }
    }

    /// SF Symbol; Meadow uses the butterfly asset instead.
    var systemImage: String {
        switch self {
        case .mobile: "iphone"
        case .meadow: "MeadowButterfly"
        case .home: "house.fill"
        case .work: "briefcase.fill"
        case .burner: "flame.fill"
        }
    }

    /// Mobile and Meadow rows always exist, can't be deleted, and keep their type.
    var isPermanent: Bool { self == .mobile || self == .meadow }
}

/// A decrypted contact.
nonisolated struct ContactItem: Identifiable, Hashable, Sendable {
    struct PhoneNumber: Hashable, Sendable {
        var number: String
        var type: ContactNumberType
    }

    let id: String
    var localId: String?
    var firstName: String
    var lastName: String?
    var notes: String?
    /// In their saved order.
    var phoneNumbers: [PhoneNumber]
    var favorite: Bool
    var mediaStorageKey: String?
    var sortPriority: Int
    var favoriteColor: String?

    var name: String { [firstName, lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ") }

    var initials: String {
        [firstName, lastName ?? ""].compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

/// The create / edit form (meadow-web's contactNumberTypes.ts).
nonisolated struct ContactForm: Equatable {
    var name = ""
    var phoneNumbers: [ContactItem.PhoneNumber] = ContactForm.withPermanentNumbers([])

    init() {}

    init(_ contact: ContactItem) {
        name = contact.name
        phoneNumbers = Self.withPermanentNumbers(contact.phoneNumbers)
    }

    /// Mobile and Meadow first (empty if missing), then the rest.
    static func withPermanentNumbers(_ numbers: [ContactItem.PhoneNumber]) -> [ContactItem.PhoneNumber] {
        let permanent = ContactNumberType.allCases.filter(\.isPermanent).map { type in
            numbers.first { $0.type == type } ?? .init(number: "", type: type)
        }
        return permanent + numbers.filter { !$0.type.isPermanent }
    }

    /// The type "Add number" adds next, or nil when every type is used.
    var nextAvailableType: ContactNumberType? {
        ContactNumberType.allCases.first { type in !phoneNumbers.contains { $0.type == type } }
    }

    /// Types a row can switch to: its own, or any unused non-permanent one.
    func availableTypes(forRow index: Int) -> [ContactNumberType] {
        let used = phoneNumbers.enumerated().filter { $0.offset != index }.map(\.element.type)
        return ContactNumberType.allCases.filter { !$0.isPermanent && ($0 == phoneNumbers[index].type || !used.contains($0)) }
    }

    var validationError: String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter a name" }
        if !phoneNumbers.contains(where: { !$0.number.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return "Enter a phone number"
        }
        return nil
    }

    /// "Daniel Khorrami Jr" → ("Daniel", "Khorrami Jr").
    var splitName: (first: String, last: String?) {
        let parts = name.trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init)
        return (parts.first ?? "", parts.count > 1 ? parts.dropFirst().joined(separator: " ") : nil)
    }

    /// Filled-in numbers, positioned in order.
    var numbersToSave: [ContactItem.PhoneNumber] {
        phoneNumbers
            .map { .init(number: $0.number.trimmingCharacters(in: .whitespaces), type: $0.type) }
            .filter { !$0.number.isEmpty }
    }
}

nonisolated enum PhoneFormatting {
    /// "(425) 247-8890" for US numbers, otherwise as typed.
    static func display(_ input: String) -> String {
        let digits = input.filter(\.isNumber)
        let national = digits.count == 11 && digits.hasPrefix("1") ? String(digits.dropFirst()) : digits
        guard national.count == 10, !input.hasPrefix("+") || digits.hasPrefix("1") else { return input }
        let a = national.prefix(3), b = national.dropFirst(3).prefix(3), c = national.suffix(4)
        return "(\(a)) \(b)-\(c)"
    }

    /// E.164 with a US default, like libphonenumber's parsePhoneNumber(_, "US").
    static func normalized(_ input: String) -> String {
        let digits = input.filter(\.isNumber)
        if input.trimmingCharacters(in: .whitespaces).hasPrefix("+") { return "+" + digits }
        if digits.count == 10 { return "+1" + digits }
        if digits.count == 11 && digits.hasPrefix("1") { return "+" + digits }
        return input.trimmingCharacters(in: .whitespaces)
    }
}
