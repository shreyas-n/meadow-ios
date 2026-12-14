//
//  HomeTests.swift
//  MeadowHubTests
//

import CoreLocation
import CryptoKit
import Foundation
import Security
import Testing
@testable import MeadowHub

/// The fixtures were made with WebCrypto, using the same calls as meadow-web's
/// src/utils/crypto.ts (AES-KW wrapKey, AES-GCM encrypt), so these prove the
/// app reads what the web and the Meadow write.
struct MeadowCryptoTests {
    let kek = SymmetricKey(data: Data(base64Encoded: "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=")!)
    let wrappedDek = "LWjFmeGXnsE4SrjJaYz802kOuWTgqLKo72LB20+4F2zIt/3cvD0O7w=="

    @Test func unwrapsADekAndDecryptsATextField() throws {
        let dek = try MeadowCrypto.unwrapDEK(wrappedDek, kek: kek)
        let text = try MeadowCrypto.decryptField("ebEZZ/kIMze2ejmwBq/EkfyYNyGPcse5iyop6q0h:AAMGCQwPEhUYGx4h", dek: dek)
        #expect(text == "Groceries 🥭")
    }

    @Test func decryptsAFile() throws {
        let dek = try MeadowCrypto.unwrapDEK(wrappedDek, kek: kek)
        let file = Data(base64Encoded: "ZGVmZ2hpamtsbW5v6rpYbVcBzcPEfuaJHTMDF9Gq+FnjcnBm")!
        #expect(try MeadowCrypto.decryptFile(file, dek: dek) == Data("JPEGDATA".utf8))
    }

    @Test func rejectsTheWrongKek() {
        #expect(throws: (any Error).self) {
            try MeadowCrypto.unwrapDEK(wrappedDek, kek: SymmetricKey(size: .bits256))
        }
    }

    @Test func spkiRoundTripsThroughPkcs1() throws {
        let pkcs1 = try Self.rsaKeyPair().publicPKCS1
        let spki = DER.spki(fromPKCS1: pkcs1)
        #expect(spki.count == pkcs1.count + 24)
        #expect(try DER.pkcs1(fromSPKI: spki) == pkcs1)
    }

    /// What the server does with /decryptedUrl: decrypt our RSA-OAEP(SHA-256) payload with its private key.
    @Test func encryptsTheDekToTheServersSpkiKey() throws {
        let pair = try Self.rsaKeyPair()
        let dek = SymmetricKey(size: .bits256)

        let encrypted = try MeadowCrypto.encryptDEKForServer(dek, publicKeyBase64: DER.spki(fromPKCS1: pair.publicPKCS1).base64EncodedString())

        var error: Unmanaged<CFError>?
        let decrypted = SecKeyCreateDecryptedData(
            pair.privateKey, .rsaEncryptionOAEPSHA256, Data(base64Encoded: encrypted)! as CFData, &error
        ) as Data?
        #expect(decrypted == dek.withUnsafeBytes { Data($0) })
    }

    @Test func readsUrlSafeBase64() {
        #expect(Data(base64URLOrStandard: "-_8") == Data([0xFB, 0xFF]))
    }

    private static func rsaKeyPair() throws -> (privateKey: SecKey, publicPKCS1: Data) {
        let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048]
        var error: Unmanaged<CFError>?
        let privateKey = try #require(SecKeyCreateRandomKey(attributes as CFDictionary, &error))
        let publicKey = try #require(SecKeyCopyPublicKey(privateKey))
        let pkcs1 = try #require(SecKeyCopyExternalRepresentation(publicKey, &error) as Data?)
        return (privateKey, pkcs1)
    }
}

struct HomeFormattingTests {
    let now = Date(timeIntervalSince1970: 1_765_756_800) // Mon Dec 15 2025 00:00 UTC

    @Test func pluralizes() {
        #expect(HomeFormatting.pluralize(1, "photo", "photos") == "1 photo")
        #expect(HomeFormatting.pluralize(17_283, "item", "items") == "17,283 items")
    }

    @Test func timestampsUse24HourPeriods() {
        let t = now.timeIntervalSince1970
        #expect(HomeFormatting.timestamp(t - 3_600, now: now) == "Today")
        #expect(HomeFormatting.timestamp(t - 86_400 - 60, now: now) == "Yesterday")
    }

    @Test func timeAgo() {
        let t = now.timeIntervalSince1970
        #expect(HomeFormatting.timeAgo(t - 30, now: now) == "Just now")
        #expect(HomeFormatting.timeAgo(t - 60, now: now) == "1 minute ago")
        #expect(HomeFormatting.timeAgo(t - 3 * 3_600, now: now) == "3 hours ago")
        #expect(HomeFormatting.timeAgo(t - 3 * 86_400, now: now) == "3 days ago")
        #expect(HomeFormatting.timeAgo(t - 65 * 86_400, now: now) == "2 months ago")
    }

    @Test func syncCaptions() {
        let t = now.timeIntervalSince1970
        #expect(HomeFormatting.syncCaption(DeviceSyncStatus(status: "pending", error: nil, updatedAt: t), now: now) == "Pending sync")
        #expect(HomeFormatting.syncCaption(DeviceSyncStatus(status: "syncing", error: nil, updatedAt: t), now: now) == "Syncing")
        #expect(HomeFormatting.syncCaption(DeviceSyncStatus(status: "synced", error: nil, updatedAt: t - 2 * 86_400), now: now) == "Synced 2 days ago")
        #expect(HomeFormatting.syncCaption(DeviceSyncStatus(status: "synced", error: nil, updatedAt: t - 60), now: now).hasPrefix("Synced "))
    }

    @Test func milesRoundToOneDecimal() {
        #expect(HomeFormatting.miles(5_069.5) == "3.2")
        #expect(HomeFormatting.miles(1_609.344) == "1")
    }

    @Test func notePreviewDropsListMarkers() {
        #expect(HomeFormatting.notePreview("- Lime\n- [ ] Coconut\n  * [x] Bowl\nPlain") == "Lime\nCoconut\nBowl\nPlain")
    }

    @Test func parsesGpxTrackPoints() {
        let gpx = #"<gpx><trk><trkseg><trkpt lat="34.1" lon="-118.2"/><trkpt lat="34.2" lon="-118.3"><ele>5</ele></trkpt></trkseg></trk></gpx>"#
        let points = WorkoutRoute.parse(Data(gpx.utf8))
        #expect(points.count == 2)
        #expect(points.last?.latitude == 34.2)
    }
}

struct HomeDecodingTests {
    /// Shaped like meadow-backend's MediaBlueprint / WorkoutBlueprint / NoteBlueprint / NoteContentBlueprint output.
    @Test func decodesRecents() throws {
        let json = #"""
        {"photos":[{"id":"m1","mediaType":"photo","contentType":"image/jpeg","videoDurationMS":null,"isWallpaper":false,"createdAt":1765700000,"dek":"abc","dekWrappedByKeyId":"k1"}],
         "lastWorkout":{"id":"w1","userId":1,"name":"Morning run","workoutType":"run","durationMS":1800000,"distanceMeters":5069.5,"altitudeGainMeters":12.5,"altitudeLossMeters":10,"localId":"l1","startNeighborhoodName":"Echo Park","updatedAt":1765700000,"createdAt":1765700000},
         "lastNote":{"id":"n1","name":"enc:iv","audioDurationMS":null,"textContentPreview":null,"localId":"l2","noteType":"text","createdAt":1765700000,"updatedAt":1765700001,"dek":"abc","dekWrappedByKeyId":"k1"},
         "lastNoteContent":{"id":"c1","noteId":"n1","textContent":"enc:iv","textContentPreview":null,"contentType":"text/markdown","dek":"abc","dekWrappedByKeyId":"k1"}}
        """#
        let recents = try JSONDecoder().decode(RecentsResponse.self, from: Data(json.utf8))
        #expect(recents.photos.count == 1)
        #expect(recents.lastWorkout?.name == "Morning run")
        #expect(recents.lastNote?.id == "n1")
    }
}
