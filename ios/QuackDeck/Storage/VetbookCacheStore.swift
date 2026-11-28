import CryptoKit
import Foundation

final class VetbookCacheStore: @unchecked Sendable {
    static let shared = VetbookCacheStore()

    private let baseDirectory: URL
    private let fileManager: FileManager
    private let lock = NSLock()
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(baseDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.baseDirectory = appSupport
                .appendingPathComponent("QuackDeck", isDirectory: true)
                .appendingPathComponent("VetBooks", isDirectory: true)
        }

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    func load(robotId: String) -> CachedVetbook? {
        lock.lock()
        defer { lock.unlock() }
        return readLocked(robotId: robotId)
    }

    func loadAll() -> [String: CachedVetbook] {
        lock.lock()
        defer { lock.unlock() }
        guard let urls = try? fileManager.contentsOfDirectory(
            at: baseDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return [:]
        }
        var out: [String: CachedVetbook] = [:]
        for url in urls where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let cached = try? decoder.decode(CachedVetbook.self, from: data) else {
                continue
            }
            out[cached.robotId] = cached
        }
        return out
    }

    @discardableResult
    func saveBook(
        _ book: Vetbook,
        robotId: String,
        duckName: String,
        fetchedAt: Date = Date()
    ) throws -> CachedVetbook {
        lock.lock()
        defer { lock.unlock() }
        let existing = readLocked(robotId: robotId)
        let resolvedName = duckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (existing?.duckName ?? robotId)
            : duckName
        let cached = CachedVetbook(
            robotId: robotId,
            duckName: resolvedName,
            book: book,
            fetchedAt: fetchedAt,
            pendingNotes: existing?.pendingNotes ?? []
        )
        try writeLocked(cached)
        return cached
    }

    @discardableResult
    func enqueuePendingNote(
        robotId: String,
        duckName: String,
        note: PendingVetbookNote
    ) throws -> CachedVetbook {
        lock.lock()
        defer { lock.unlock() }
        var cached = readLocked(robotId: robotId) ?? CachedVetbook(
            robotId: robotId,
            duckName: duckName,
            book: Vetbook().repaired(),
            fetchedAt: Date(),
            pendingNotes: []
        )
        if !duckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            cached.duckName = duckName
        }
        if !cached.pendingNotes.contains(where: { $0.id == note.id }) {
            cached.pendingNotes.append(note)
        }
        try writeLocked(cached)
        return cached
    }

    @discardableResult
    func removePendingNote(robotId: String, noteId: UUID) throws -> CachedVetbook? {
        lock.lock()
        defer { lock.unlock() }
        guard var cached = readLocked(robotId: robotId) else { return nil }
        cached.pendingNotes.removeAll { $0.id == noteId }
        try writeLocked(cached)
        return cached
    }

    @discardableResult
    func insertPendingNote(
        robotId: String,
        duckName: String,
        note: PendingVetbookNote,
        at index: Int
    ) throws -> CachedVetbook {
        lock.lock()
        defer { lock.unlock() }
        var cached = readLocked(robotId: robotId) ?? CachedVetbook(
            robotId: robotId,
            duckName: duckName,
            book: Vetbook().repaired(),
            fetchedAt: Date(),
            pendingNotes: []
        )
        if !duckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            cached.duckName = duckName
        }
        if !cached.pendingNotes.contains(where: { $0.id == note.id }) {
            let clamped = max(0, min(index, cached.pendingNotes.count))
            cached.pendingNotes.insert(note, at: clamped)
        }
        try writeLocked(cached)
        return cached
    }

    @discardableResult
    func markPendingNoteUncertain(
        robotId: String,
        noteId: UUID,
        uncertain: Bool
    ) throws -> CachedVetbook? {
        lock.lock()
        defer { lock.unlock() }
        guard var cached = readLocked(robotId: robotId),
              let idx = cached.pendingNotes.firstIndex(where: { $0.id == noteId }) else {
            return nil
        }
        cached.pendingNotes[idx].deliveryUncertain = uncertain
        try writeLocked(cached)
        return cached
    }

    func delete(robotId: String) {
        lock.lock()
        defer { lock.unlock() }
        let hashedUrl = fileURL(for: robotId)
        try? fileManager.removeItem(at: hashedUrl)
        // Also clean up any legacy sanitized filename belonging to the same robotId
        let legacyUrl = legacyFileURL(for: robotId)
        if legacyUrl != hashedUrl,
           let data = try? Data(contentsOf: legacyUrl),
           let cached = try? decoder.decode(CachedVetbook.self, from: data),
           cached.robotId == robotId {
            try? fileManager.removeItem(at: legacyUrl)
        }
    }

    // MARK: - Helpers

    private func readLocked(robotId: String) -> CachedVetbook? {
        let primary = fileURL(for: robotId)
        if let data = try? Data(contentsOf: primary),
           let cached = try? decoder.decode(CachedVetbook.self, from: data),
           cached.robotId == robotId {
            return cached
        }
        let legacy = legacyFileURL(for: robotId)
        if legacy != primary,
           let data = try? Data(contentsOf: legacy),
           let cached = try? decoder.decode(CachedVetbook.self, from: data),
           cached.robotId == robotId {
            return cached
        }
        return nil
    }

    private func writeLocked(_ cached: CachedVetbook) throws {
        try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let data = try encoder.encode(cached)
        let url = fileURL(for: cached.robotId)
        try data.write(to: url, options: [.atomic])
    }

    private func fileURL(for robotId: String) -> URL {
        let digest = SHA256.hash(data: Data(robotId.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return baseDirectory.appendingPathComponent("\(hex).json", isDirectory: false)
    }

    private func legacyFileURL(for robotId: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let sanitized = robotId.unicodeScalars.map { scalar in
            allowed.contains(scalar) ? Character(scalar) : "_"
        }
        let stem = sanitized.isEmpty ? "duck" : String(sanitized)
        return baseDirectory.appendingPathComponent("\(stem).json", isDirectory: false)
    }
}
