//
//  MeadowCrypto.swift
//  MeadowHub
//
//  The same end-to-end encryption meadow-web uses (src/utils/crypto.ts,
//  src/hooks/use-kek.ts):
//
//  - The user's KEK comes from POST /sessions/retrieveKEK, RSA-OAEP(SHA-256)
//    encrypted to a throwaway key pair made for the request.
//  - Each item's DEK is AES-KW wrapped with the KEK.
//  - Files are 12-byte IV + AES-GCM ciphertext + tag. Text fields are
//    "base64(ciphertext+tag):base64(iv)".
//

import CryptoKit
import Foundation
import Security

nonisolated enum MeadowCryptoError: Error {
    case keyGeneration
    case badBase64
    case rsa
    case malformedField
}

nonisolated enum MeadowCrypto {
    // MARK: KEK

    /// Fetches and decrypts the signed-in user's KEK and its id.
    static func retrieveKEK(api: MeadowAPI) async throws -> (key: SymmetricKey, keyId: String) {
        let (privateKey, publicKey) = try makeKeyPair()
        let response = try await api.retrieveKEK(publicKey: publicKey)
        var error: Unmanaged<CFError>?

        guard let encrypted = Data(base64URLOrStandard: response.encryptedKEK) else {
            throw MeadowCryptoError.badBase64
        }
        guard let kek = SecKeyCreateDecryptedData(
            privateKey, .rsaEncryptionOAEPSHA256, encrypted as CFData, &error
        ) as Data? else { throw MeadowCryptoError.rsa }

        return (SymmetricKey(data: kek), response.keyId)
    }

    // MARK: DEKs and payloads

    static func unwrapDEK(_ wrappedBase64: String, kek: SymmetricKey) throws -> SymmetricKey {
        guard let wrapped = Data(base64Encoded: wrappedBase64) else { throw MeadowCryptoError.badBase64 }
        return try AES.KeyWrap.unwrap(wrapped, using: kek)
    }

    /// A file: 12-byte IV, then ciphertext with the 16-byte GCM tag at the end.
    static func decryptFile(_ data: Data, dek: SymmetricKey) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: dek)
    }

    /// A text field: "base64(ciphertext+tag):base64(iv)".
    static func decryptField(_ field: String, dek: SymmetricKey) throws -> String {
        let parts = field.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let ciphertext = Data(base64Encoded: parts[0]),
              let iv = Data(base64Encoded: parts[1])
        else { throw MeadowCryptoError.malformedField }

        let plaintext = try AES.GCM.open(AES.GCM.SealedBox(combined: iv + ciphertext), using: dek)
        guard let text = String(data: plaintext, encoding: .utf8) else { throw MeadowCryptoError.malformedField }
        return text
    }

    // MARK: Writing (notes)

    /// A fresh AES-256 DEK and its AES-KW wrap with the KEK, ready to send as `dekData`.
    static func newDEK(kek: SymmetricKey, keyId: String) throws -> (dek: SymmetricKey, dekData: DEKData) {
        let dek = SymmetricKey(size: .bits256)
        let wrapped = try AES.KeyWrap.wrap(dek, using: kek)
        return (dek, DEKData(key: wrapped.base64EncodedString(), wrappedByKeyId: keyId, kekHash: kekHash(kek)))
    }

    /// Proves which KEK wrapped a DEK: base64(HMAC-SHA256(kek, "meadow-kek-proof-v1")), like use-kek.ts.
    static func kekHash(_ kek: SymmetricKey) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: Data("meadow-kek-proof-v1".utf8), using: kek)
        return Data(mac).base64EncodedString()
    }

    /// The inverse of `decryptField`: "base64(ciphertext+tag):base64(iv)".
    static func encryptField(_ plaintext: String, dek: SymmetricKey) throws -> String {
        let box = try AES.GCM.seal(Data(plaintext.utf8), using: dek)
        let iv = Data(box.nonce)
        return "\((box.ciphertext + box.tag).base64EncodedString()):\(iv.base64EncodedString())"
    }

    // MARK: One-off RSA key pairs (device location)

    /// A throwaway RSA-OAEP key pair; `publicKey` is base64 SPKI for the server.
    static func makeKeyPair() throws -> (privateKey: SecKey, publicKey: String) {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
        ]
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(privateKey),
              let pkcs1 = SecKeyCopyExternalRepresentation(publicKey, &error) as Data?
        else { throw MeadowCryptoError.keyGeneration }
        return (privateKey, DER.spki(fromPKCS1: pkcs1).base64EncodedString())
    }

    /// A base64 RSA-OAEP(SHA-256) string encrypted to `privateKey`'s public half.
    static func decryptString(_ base64: String, privateKey: SecKey) throws -> String {
        guard let data = Data(base64URLOrStandard: base64) else { throw MeadowCryptoError.badBase64 }
        var error: Unmanaged<CFError>?
        guard let plain = SecKeyCreateDecryptedData(privateKey, .rsaEncryptionOAEPSHA256, data as CFData, &error) as Data?,
              let text = String(data: plain, encoding: .utf8)
        else { throw MeadowCryptoError.rsa }
        return text
    }

    /// Hands a DEK to the server (to decrypt a video) by encrypting it to the
    /// one-off SPKI public key from POST /media/:id/decryptedUrl/key.
    static func encryptDEKForServer(_ dek: SymmetricKey, publicKeyBase64: String) throws -> String {
        guard let spki = Data(base64Encoded: publicKeyBase64) else { throw MeadowCryptoError.badBase64 }

        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
        ]
        var error: Unmanaged<CFError>?
        let pkcs1 = try DER.pkcs1(fromSPKI: spki)
        guard let publicKey = SecKeyCreateWithData(pkcs1 as CFData, attributes as CFDictionary, &error)
        else { throw MeadowCryptoError.rsa }

        let raw = dek.withUnsafeBytes { Data($0) }
        guard let encrypted = SecKeyCreateEncryptedData(
            publicKey, .rsaEncryptionOAEPSHA256, raw as CFData, &error
        ) as Data? else { throw MeadowCryptoError.rsa }

        return encrypted.base64EncodedString()
    }
}

/// `dekData` in request bodies (meadow-web's DekData).
nonisolated struct DEKData: Codable, Equatable, Sendable {
    let key: String
    let wrappedByKeyId: String
    let kekHash: String
}

/// Just enough DER to convert RSA public keys between Security's PKCS#1 and
/// the SubjectPublicKeyInfo the server reads and writes.
nonisolated enum DER {
    /// AlgorithmIdentifier { rsaEncryption, NULL }
    private static let rsaAlgorithmIdentifier: [UInt8] = [
        0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00,
    ]

    static func spki(fromPKCS1 pkcs1: Data) -> Data {
        let bitString = tlv(0x03, [0x00] + pkcs1)
        return tlv(0x30, Data(rsaAlgorithmIdentifier) + bitString)
    }

    /// Returns the RSAPublicKey inside an SPKI; passes PKCS#1 through unchanged.
    static func pkcs1(fromSPKI spki: Data) throws -> Data {
        let bytes = [UInt8](spki)
        var index = 0

        func readHeader(expecting tag: UInt8) throws -> Int {
            guard index < bytes.count, bytes[index] == tag else { throw MeadowCryptoError.rsa }
            index += 1
            guard index < bytes.count else { throw MeadowCryptoError.rsa }
            let first = bytes[index]
            index += 1
            if first < 0x80 { return Int(first) }
            let count = Int(first & 0x7F)
            guard count <= 4, index + count <= bytes.count else { throw MeadowCryptoError.rsa }
            var length = 0
            for _ in 0..<count {
                length = (length << 8) | Int(bytes[index])
                index += 1
            }
            return length
        }

        _ = try readHeader(expecting: 0x30)
        // PKCS#1 starts SEQUENCE { INTEGER modulus, ... }; SPKI starts SEQUENCE { SEQUENCE algorithm, ... }.
        guard index < bytes.count, bytes[index] == 0x30 else { return spki }

        let algorithmLength = try readHeader(expecting: 0x30)
        index += algorithmLength
        let bitStringLength = try readHeader(expecting: 0x03)
        guard bitStringLength > 1, index + bitStringLength <= bytes.count, bytes[index] == 0x00 else {
            throw MeadowCryptoError.rsa
        }
        return Data(bytes[(index + 1)..<(index + bitStringLength)])
    }

    private static func tlv(_ tag: UInt8, _ value: Data) -> Data {
        var out = Data([tag])
        let count = value.count
        if count < 0x80 {
            out.append(UInt8(count))
        } else {
            var lengthBytes: [UInt8] = []
            var remaining = count
            while remaining > 0 {
                lengthBytes.insert(UInt8(remaining & 0xFF), at: 0)
                remaining >>= 8
            }
            out.append(0x80 | UInt8(lengthBytes.count))
            out.append(contentsOf: lengthBytes)
        }
        out.append(value)
        return out
    }
}

nonisolated extension Data {
    /// The server sometimes sends URL-safe base64 (and may drop padding).
    init?(base64URLOrStandard string: String) {
        var normalized = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while normalized.count % 4 != 0 { normalized += "=" }
        self.init(base64Encoded: normalized)
    }
}
