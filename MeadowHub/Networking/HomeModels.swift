//
//  HomeModels.swift
//  MeadowHub
//
//  What the home screen reads. Same shapes as meadow-web's api-types.ts.
//  Timestamps are Unix seconds.
//

import Foundation

/// A photo or video. `dek` is the item's AES key wrapped with the user's KEK;
/// nil means the file isn't encrypted.
nonisolated struct MediaItem: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let mediaType: String
    let contentType: String
    let videoDurationMS: Double?
    let createdAt: Double
    let dek: String?

    var isVideo: Bool { mediaType == "video" }
}

struct Workout: Decodable, Equatable, Sendable {
    let id: String
    let name: String
    let distanceMeters: Double
    let createdAt: Double
    var workoutType: String?
    var durationMS: Double?
}

struct Note: Decodable, Hashable, Sendable {
    let id: String
    /// Encrypted when `dek` is set.
    var name: String
    let noteType: String
    let updatedAt: Double
    let dek: String?
    var createdAt: Double?
    var audioDurationMS: Double?

    var isAudio: Bool { noteType == "audio" }
}

struct NoteContent: Decodable, Hashable, Sendable {
    /// Encrypted when `dek` is set.
    var textContent: String?
    let dek: String?
    var noteId: String?
    /// The first 40 characters; encrypted when `dek` is set.
    var textContentPreview: String?
    /// For voice notes: "audio/mp4", "audio/wav", "audio/mp3".
    var contentType: String?
}

/// GET /sessions/recents
struct RecentsResponse: Decodable, Sendable {
    let photos: [MediaItem]
    let lastWorkout: Workout?
    let lastNote: Note?
    let lastNoteContent: NoteContent?
}

/// GET /sessions/statSummary
struct StatSummary: Decodable, Equatable, Sendable {
    let mediaCount: Int
    let workoutCount: Int
    let noteCount: Int
    let contactsCount: Int
}

struct DeviceSyncStatus: Decodable, Equatable, Sendable {
    let status: String
    let error: String?
    let updatedAt: Double
}

/// GET /devices/user/profiles/meadowV1/syncStatus
struct DeviceSyncStatusResponse: Decodable, Sendable {
    let deviceSyncStatus: DeviceSyncStatus?
}

/// POST /sessions/retrieveKEK
struct KEKResponse: Decodable, Sendable {
    let encryptedKEK: String
    let keyId: String
}

/// GET /media
struct MediaListResponse: Decodable, Sendable {
    let nextCursor: String?
    let totalCount: Int
    let mediaItems: [MediaItem]
}

/// GET /media/:id/url and /media/:id/thumbnailUrl
struct MediaURLResponse: Decodable, Sendable {
    let downloadUrl: String?
    let url: String?
}

/// POST /media/:id/decryptedUrl/key
struct MediaDecryptionKeyResponse: Decodable, Sendable {
    let publicKey: String
}

/// /media/:id/decryptedUrl: the server decrypts videos for download.
struct DecryptedMediaURLResponse: Decodable, Sendable {
    let status: String
    let downloadUrl: String?
}

/// GET /fitness/workouts/:id/gpx
struct WorkoutGpxResponse: Decodable, Sendable {
    let url: String
}

// MARK: Notes

/// GET /notes
struct NotesPage: Decodable, Sendable {
    let nextCursor: String?
    let notes: [Note]
    let contents: [String: NoteContent]
}

/// GET /notes/:id, POST /notes, POST /notes/:id/updateNoteTextContent, PUT /notes/:id
struct NoteResponse: Decodable, Sendable {
    let note: Note
    let content: NoteContent?
}

/// GET /notes/:id/audioUrl
struct NoteAudioURLResponse: Decodable, Sendable {
    let url: String
}
