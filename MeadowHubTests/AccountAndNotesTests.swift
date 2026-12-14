//
//  AccountAndNotesTests.swift
//  MeadowHubTests
//

import CryptoKit
import Foundation
import Security
import Testing
import UIKit
@testable import MeadowHub

@MainActor
struct NoteCryptoTests {
    /// Same KEK as the WebCrypto fixtures in HomeTests.
    let kek = SymmetricKey(data: Data(base64Encoded: "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=")!)

    @Test func kekHashMatchesTheWebsHMAC() {
        // base64(HMAC-SHA256(kek, "meadow-kek-proof-v1")), computed with Python's hmac.
        #expect(MeadowCrypto.kekHash(kek) == "srOC0BGD/INIdrZM0fd9AVOlrcCF5QdcDCg5wT2WCxM=")
    }

    @Test func newDEKUnwrapsWithTheKEK() throws {
        let (dek, dekData) = try MeadowCrypto.newDEK(kek: kek, keyId: "key-1")
        #expect(dekData.wrappedByKeyId == "key-1")
        let unwrapped = try MeadowCrypto.unwrapDEK(dekData.key, kek: kek)
        #expect(unwrapped == dek)
    }

    @Test func encryptedFieldsRoundTripInTheWebsFormat() throws {
        let dek = SymmetricKey(size: .bits256)
        let field = try MeadowCrypto.encryptField("Kale, Banana 🍌", dek: dek)
        let parts = field.split(separator: ":")
        #expect(parts.count == 2)
        #expect(Data(base64Encoded: String(parts[1]))?.count == 12)
        #expect(try MeadowCrypto.decryptField(field, dek: dek) == "Kale, Banana 🍌")
    }

    @Test func decryptsLocationFieldsEncryptedToOurKey() throws {
        let (privateKey, publicKeyBase64) = try MeadowCrypto.makeKeyPair()
        // Encrypt like the Meadow does: RSA-OAEP SHA-256 to the SPKI we sent.
        let spki = try #require(Data(base64Encoded: publicKeyBase64))
        let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPublic]
        let publicKey = try #require(SecKeyCreateWithData(try DER.pkcs1(fromSPKI: spki) as CFData, attributes as CFDictionary, nil))
        let encrypted = try #require(SecKeyCreateEncryptedData(publicKey, .rsaEncryptionOAEPSHA256, Data("37.8005".utf8) as CFData, nil) as Data?)
        #expect(try MeadowCrypto.decryptString(encrypted.base64EncodedString(), privateKey: privateKey) == "37.8005")
    }
}

@MainActor
struct AccountDecodingTests {
    @Test func decodesTheFullSubscription() throws {
        let json = """
        {"subscription":{"id":"s","planName":"Meadow+","createdAt":1700000000,"status":"active","customer":"c","period":"month",
          "price":"pln_x","userId":1,"updatedAt":1,"dataPeriodStart":1,"dataPeriodEnd":1800000000,
          "dataPeriodAllowanceMB":5000,"dataPeriodUsedMB":1234.5,"endedAt":null,"scheduledUgradePlanId":null},
         "cardBrand":"visa","cardLastFour":"4242","price":2000,
         "voucher":{"priceDiscount":null,"priceDiscountPercentage":20,"recurrenceType":"repeating","recurrenceDurationInMonths":12}}
        """
        let response = try JSONDecoder().decode(SubscriptionResponse.self, from: Data(json.utf8))
        #expect(response.subscription?.dataPeriodUsedMB == 1234.5)
        #expect(response.cardLastFour == "4242")
        #expect(response.voucher?.priceDiscountPercentage == 20)
    }

    @Test func decodesNotesPages() throws {
        let json = """
        {"nextCursor":null,"totalCount":1,
         "notes":[{"id":"n1","name":"abc:def","audioDurationMS":21000,"localId":"l","noteType":"audio","createdAt":1700000000,"updatedAt":1700000001,"dek":"w","dekWrappedByKeyId":"k"}],
         "contents":{"n1":{"id":"c1","noteId":"n1","textContent":null,"textContentPreview":null,"contentType":"audio/mp4","dek":"w2","dekWrappedByKeyId":"k"}}}
        """
        let page = try JSONDecoder().decode(NotesPage.self, from: Data(json.utf8))
        #expect(page.notes.first?.audioDurationMS == 21000)
        #expect(page.contents["n1"]?.contentType == "audio/mp4")
    }

    @Test func decodesDeviceStatusAndContacts() throws {
        let status = try JSONDecoder().decode(DeviceStatusResponse.self, from: Data("""
        {"deviceStatus":{"address":"a","deviceProfileId":"d","neighborhood":null,"latitude":"x","longitude":"y","batteryPercentage":75,"updatedAt":1,"createdAt":1}}
        """.utf8))
        #expect(status.deviceStatus?.batteryPercentage == 75)

        let contacts = try JSONDecoder().decode(ContactsPage.self, from: Data("""
        {"contacts":[{"id":"c","localId":null,"firstName":"Daniel","lastName":null,"notes":null,"createdAt":1,"phoneNumbers":[],
          "favorite":true,"mediaStorageKey":null,"sortPriority":0,"favoriteColor":"#F4A820","position":null,"dek":null,"dekWrappedByKeyId":null}],
         "nextCursor":null}
        """.utf8))
        #expect(contacts.contacts.first?.favoriteColor == "#F4A820")
    }
}

@MainActor
struct MembershipMathTests {
    let plans: [SubscriptionPlansResponse.Plan] = [
        .init(id: "a", name: "Meadow", description: nil, priceAmount: 1_000, dataAllowanceMB: 1_000),
        .init(id: "b", name: "Meadow+", description: nil, priceAmount: 2_000, dataAllowanceMB: 5_000),
        .init(id: "c", name: "Unlimited", description: nil, priceAmount: 3_000, dataAllowanceMB: -1),
    ]

    @Test func upgradeCaptionNamesTheNextPlan() {
        let current = SubscriptionResponse.Subscription(status: "active", planName: "Meadow", price: "a", period: "month")
        #expect(MembershipMath.upgradeCaption(subscription: current, plans: plans, voucher: nil) == "$10 more for 5GB of data")
        let plus = SubscriptionResponse.Subscription(status: "active", planName: "Meadow+", price: "b", period: "month")
        #expect(MembershipMath.upgradeCaption(subscription: plus, plans: plans, voucher: nil) == "$10 more for unlimited data")
        let top = SubscriptionResponse.Subscription(status: "active", planName: "U", price: "c", period: "month")
        #expect(MembershipMath.upgradeCaption(subscription: top, plans: plans, voucher: nil) == "See all membership plans")
    }

    @Test func voucherDiscounts() {
        let percent = SubscriptionResponse.Voucher(priceDiscount: nil, priceDiscountPercentage: 25, recurrenceType: "forever", recurrenceDurationInMonths: nil)
        #expect(MembershipMath.discount(percent, basePrice: 2_000) == 500)
        #expect(MembershipMath.voucherMonthsRemaining(percent, startedAt: nil) == nil)
        let fixed = SubscriptionResponse.Voucher(priceDiscount: 5_000, priceDiscountPercentage: nil, recurrenceType: "repeating", recurrenceDurationInMonths: 3)
        #expect(MembershipMath.discount(fixed, basePrice: 2_000) == 2_000)
        #expect(MembershipMath.voucherMonthsRemaining(fixed, startedAt: Date.now.timeIntervalSince1970) == 3)
    }

    @Test func formatsPricesAndData() {
        #expect(MembershipMath.price(2_000) == "20")
        #expect(MembershipMath.price(1_999) == "19.99")
        #expect(MembershipMath.gigabytes(1_830) == "1.8")
        #expect(MembershipMath.gigabytes(5_000) == "5")
    }
}

@MainActor
struct NoteFormattingTests {
    @Test func durations() {
        #expect(NoteFormatting.duration(202_000) == "3:22")
        #expect(NoteFormatting.duration(3_723_000) == "1:02:03")
        #expect(NoteFormatting.spokenDuration(21_000) == "21 sec")
        #expect(NoteFormatting.spokenDuration(202_000) == "3 min 22 sec")
    }

    @Test func sections() {
        let now = Date.now
        #expect(NoteFormatting.section(now.timeIntervalSince1970, now: now) == "Today")
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        #expect(NoteFormatting.section(yesterday.timeIntervalSince1970, now: now) == "Yesterday")
    }
}

@MainActor
struct WallpaperCropTests {
    @Test func cropsTheSquareUnderTheFrame() throws {
        // 200×100 image: left half red, right half blue.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100), format: format).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            UIColor.blue.setFill(); context.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
        }
        // Frame side 100pt covers the image's height; the image shows at 200×100.
        // Offset +50 moves the image right, so the frame sees the left (red) half.
        let cropped = CropWallpaperPage.crop(image, side: 100, displaySize: CGSize(width: 200, height: 100), offset: CGSize(width: 50, height: 0))
        #expect(cropped.size == CGSize(width: 100, height: 100))
        let pixel = try #require(cropped.pixelColor(x: 50, y: 50))
        #expect(pixel.red > 0.9 && pixel.blue < 0.1)
    }
}

private extension UIImage {
    func pixelColor(x: Int, y: Int) -> (red: CGFloat, blue: CGFloat)? {
        guard let cgImage, let data = cgImage.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        let i = y * cgImage.bytesPerRow + x * (cgImage.bitsPerPixel / 8)
        // BGRA from UIGraphicsImageRenderer.
        let isBGRA = cgImage.bitmapInfo.contains(.byteOrder32Little)
        let r = CGFloat(bytes[i + (isBGRA ? 2 : 0)]) / 255
        let b = CGFloat(bytes[i + (isBGRA ? 0 : 2)]) / 255
        return (r, b)
    }
}

@MainActor
struct NoteWaveformTests {
    @Test func measuresLoudnessPerBar() throws {
        let data = try NoteAudioModel.sampleRecording()
        let url = FileManager.default.temporaryDirectory.appending(path: "levels-test.wav")
        try data.write(to: url)
        let levels = NoteAudioModel.levels(of: url, barsPerSecond: 8)
        #expect(levels.count == 168)
        #expect(levels.max() == 1)
        #expect((levels.min() ?? 1) < 0.2)
    }
}

struct NoteMarkdownTests {
    @Test func parsesListLines() {
        let lines = NoteMarkdown.lines("Groceries\n- Kale\n  - [ ] Banana\n- [x] Pudding")
        #expect(lines[0].list == nil)
        #expect(lines[1].list?.marker == .bullet)
        #expect(lines[2].list?.marker == .unchecked)
        #expect(lines[2].list?.level == 1)
        #expect(lines[3].list?.marker == .checked)
    }

    @Test func togglesCheckboxes() {
        #expect(NoteMarkdown.toggleCheckbox("- [ ] Kale", lineStart: 0) == "- [x] Kale")
        #expect(NoteMarkdown.toggleCheckbox("a\n  - [X] Kale", lineStart: 2) == "a\n  - [ ] Kale")
        #expect(NoteMarkdown.toggleCheckbox("- Kale", lineStart: 0) == nil)
    }

    @Test func enterContinuesTheList() {
        let checklist = NoteMarkdown.applyListEditing(old: "- [x] Kale", new: "- [x] Kale\n", caret: 11)
        #expect(checklist == .init(text: "- [x] Kale\n- [ ] ", caret: 17))
        let bullet = NoteMarkdown.applyListEditing(old: "  - Kale", new: "  - Kale\n", caret: 9)
        #expect(bullet == .init(text: "  - Kale\n  - ", caret: 13))
    }

    @Test func enterOnAnEmptyItemEndsTheList() {
        let edit = NoteMarkdown.applyListEditing(old: "- Kale\n- ", new: "- Kale\n- \n", caret: 10)
        #expect(edit == .init(text: "- Kale\n", caret: 7))
    }

    @Test func backspaceRemovesOrOutdentsTheMarker() {
        // Deleting the space after "- [ ]" on a top-level item drops the marker.
        let removed = NoteMarkdown.applyListEditing(old: "- [ ] Kale", new: "- [ ]Kale", caret: 5)
        #expect(removed == .init(text: "Kale", caret: 0))
        let outdented = NoteMarkdown.applyListEditing(old: "  - Kale", new: "  -Kale", caret: 3)
        #expect(outdented == .init(text: "- Kale", caret: 2))
    }

    @Test func bracketsBecomeACheckbox() {
        let edit = NoteMarkdown.applyListEditing(old: "[]", new: "[] ", caret: 3)
        #expect(edit == .init(text: "- [ ] ", caret: 6))
    }

    @Test func plainTypingIsLeftAlone() {
        #expect(NoteMarkdown.applyListEditing(old: "Kal", new: "Kale", caret: 4) == nil)
    }
}

struct PhotosTests {
    private func item(_ id: String, _ createdAt: Date) -> MediaItem {
        MediaItem(id: id, mediaType: "photo", contentType: "image/jpeg", videoDurationMS: nil,
                  createdAt: createdAt.timeIntervalSince1970, dek: nil)
    }

    @Test func splitsTodayFromTheRest() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))!
        let sections = PhotosStore.sections(
            [item("a", now), item("b", now.addingTimeInterval(-60)), item("c", now.addingTimeInterval(-3 * 86_400))],
            now: now, calendar: calendar
        )
        #expect(sections.map(\.title) == ["Today", "All photos"])
        #expect(sections[0].items.map(\.id) == ["a", "b"])
        #expect(PhotosStore.sections([item("c", now.addingTimeInterval(-3 * 86_400))], now: now).map(\.title) == ["All photos"])
    }

    @Test func roundsTheOutsideCornersOfAShortLastRow() {
        // 5 items in 3 columns: row 0 = 0 1 2, row 1 = 3 4.
        let c = { PhotoGridCorners.corners(index: $0, count: 5, columns: 3) }
        #expect(c(0) == .init(topLeading: true))
        #expect(c(2) == .init(topTrailing: true, bottomTrailing: true))
        #expect(c(3) == .init(bottomLeading: true))
        #expect(c(4) == .init(bottomTrailing: true))
        // One item: all four.
        #expect(PhotoGridCorners.corners(index: 0, count: 1, columns: 3)
                == .init(topLeading: true, topTrailing: true, bottomLeading: true, bottomTrailing: true))
    }

    @Test func formatsVideoDurations() {
        #expect(PhotoFormatting.duration(42_000) == "0:42")
        #expect(PhotoFormatting.duration(3_790_000) == "1:03:10")
    }
}

struct ContactFormTests {
    @Test func alwaysHasMobileAndMeadowFirst() {
        let form = ContactForm()
        #expect(form.phoneNumbers.map(\.type) == [.mobile, .meadow])
        var item = ContactItem(id: "1", firstName: "Daniel", lastName: "K", phoneNumbers: [
            .init(number: "1", type: .work), .init(number: "2", type: .meadow),
        ], favorite: false, sortPriority: -1)
        item.localId = nil
        #expect(ContactForm(item).phoneNumbers.map(\.type) == [.mobile, .meadow, .work])
        #expect(ContactForm(item).name == "Daniel K")
    }

    @Test func addsEachTypeOnce() {
        var form = ContactForm()
        #expect(form.nextAvailableType == .home)
        form.phoneNumbers.append(.init(number: "", type: .home))
        #expect(form.availableTypes(forRow: 2) == [.home, .work, .burner])
        form.phoneNumbers.append(.init(number: "", type: .work))
        form.phoneNumbers.append(.init(number: "", type: .burner))
        #expect(form.nextAvailableType == nil)
        #expect(form.availableTypes(forRow: 3) == [.work])
    }

    @Test func validatesAndSplitsTheName() {
        var form = ContactForm()
        #expect(form.validationError == "Enter a name")
        form.name = "  Daniel  Khorrami Jr "
        #expect(form.validationError == "Enter a phone number")
        form.phoneNumbers[1].number = " 4252478890 "
        #expect(form.validationError == nil)
        #expect(form.splitName.first == "Daniel")
        #expect(form.splitName.last == "Khorrami Jr")
        #expect(form.numbersToSave == [.init(number: "4252478890", type: .meadow)])
    }

    @Test func formatsAndNormalizesNumbers() {
        #expect(PhoneFormatting.display("4252478890") == "(425) 247-8890")
        #expect(PhoneFormatting.display("+14252478890") == "(425) 247-8890")
        #expect(PhoneFormatting.display("+44 20 7946 0958") == "+44 20 7946 0958")
        #expect(PhoneFormatting.normalized("(425) 247-8890") == "+14252478890")
        #expect(PhoneFormatting.normalized("1 425 247 8890") == "+14252478890")
        #expect(PhoneFormatting.normalized("+44 20 7946 0958") == "+442079460958")
    }

    @Test func updateKeepsThePhotoAndClearsLastName() throws {
        let dek = DEKData(key: "k", wrappedByKeyId: "id", kekHash: "h")
        let body = ContactBody(firstName: "f", lastName: nil, localId: nil, notes: nil, favorite: false, sortPriority: -1,
                               favoriteColor: "#737373", phoneNumbers: [], awsObjectKey: nil, isUpdate: true, dekData: dek)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as! [String: Any]
        #expect(json["lastName"] is NSNull)
        #expect(json["awsObjectKey"] == nil)
        #expect(json["favoriteColor"] == nil)
    }
}

struct FitnessTests {
    private func gpx(_ points: [(Double, Double, Double)], name: String? = "Poo Poo Point", src: String? = "AllTrails") -> Data {
        let pts = points.map { "<trkpt lat=\"\($0.0)\" lon=\"\($0.1)\"><ele>\($0.2)</ele></trkpt>" }.joined()
        let meta = (name.map { "<name>\($0)</name>" } ?? "") + (src.map { "<src>\($0)</src>" } ?? "")
        return Data("<?xml version=\"1.0\"?><gpx><trk>\(meta)<trkseg>\(pts)</trkseg></trk></gpx>".utf8)
    }

    @Test func readsStatsFromAGpx() throws {
        // ~1.1 km north, climbing 100 m then dropping 20 m.
        let track = try #require(GPXTrack.parse(gpx([(47.0, -122.0, 100), (47.005, -122.0, 200), (47.01, -122.0, 180)])))
        #expect(track.name == "Poo Poo Point")
        #expect(track.source == "AllTrails")
        let stats = try #require(track.stats)
        #expect(abs(stats.distanceMeters - 1112) < 5)
        #expect(stats.altitudeGainMeters == 100)
        #expect(stats.altitudeLossMeters == 20)
        #expect(stats.routeType == "pointToPoint")
    }

    @Test func tellsLoopsFromOutAndBacks() throws {
        let out: [(Double, Double, Double)] = (0...20).map { (47.0 + Double($0) * 0.0005, -122.0, 0) }
        let outAndBack = try #require(GPXTrack.parse(gpx(out + out.reversed()))?.stats)
        #expect(outAndBack.routeType == "outAndBack")

        // A square: up one side, back down another 800 m away.
        let up = (0...20).map { (47.0 + Double($0) * 0.0005, -122.0, 0.0) }
        let across = (0...10).map { (47.01, -122.0 + Double($0) * 0.001, 0.0) }
        let down = (0...20).map { (47.01 - Double($0) * 0.0005, -121.99, 0.0) }
        let back = (0...10).map { (47.0, -121.99 - Double($0) * 0.001, 0.0) }
        let loop = try #require(GPXTrack.parse(gpx(up + across + down + back))?.stats)
        #expect(loop.routeType == "loop")
    }

    @Test func rejectsFilesWithoutATrack() {
        #expect(GPXTrack.parse(Data("not xml".utf8))?.stats == nil)
        #expect(GPXTrack.parse(gpx([(47, -122, 0)]))?.stats == nil)
    }

    @Test func formatsLikeTheWeb() {
        #expect(FitnessFormatting.miles(4989) == "3.1")
        #expect(FitnessFormatting.miles(1609.344) == "1")
        #expect(FitnessFormatting.feet(61) == "200")
        #expect(FitnessFormatting.duration(1_495_000) == "24:55")
        #expect(FitnessFormatting.duration(3_723_000) == "1:02:03")
        #expect(FitnessFormatting.pace(durationMS: 1_479_000, meters: 4989) == "7:57")
        #expect(FitnessFormatting.routeLabel("outAndBack") == "Out & back")
    }

    @Test func datesListsLikeTheWeb() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))!
        let ago = { (days: Double) in now.addingTimeInterval(-days * 86_400).timeIntervalSince1970 }
        #expect(FitnessFormatting.listDate(ago(0), now: now, calendar: calendar) == "Today")
        #expect(FitnessFormatting.listDate(ago(1), now: now, calendar: calendar) == "Yesterday")
        #expect(FitnessFormatting.listDate(ago(12), now: now, calendar: calendar) == "Dec 2nd")
        #expect(FitnessFormatting.listDate(ago(365), now: now, calendar: calendar) == "Dec 14th, 2025")
    }
}
