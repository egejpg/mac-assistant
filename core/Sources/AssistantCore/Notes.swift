import Foundation

public struct Note: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var text: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), text: String, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Not defteri modeli. JSONFileStore<Notebook> ile diske yazılır.
public struct Notebook: Codable, Sendable, Equatable {
    public private(set) var notes: [Note]

    public init(notes: [Note] = []) {
        self.notes = notes
    }

    /// Son düzenlenen en üstte.
    public var sorted: [Note] {
        notes.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Boş ya da yalnızca boşluk içeren metni eklemez.
    @discardableResult
    public mutating func add(_ text: String, now: Date, id: UUID = UUID()) -> Note? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let note = Note(id: id, text: trimmed, createdAt: now, updatedAt: now)
        notes.append(note)
        return note
    }

    @discardableResult
    public mutating func update(id: UUID, text: String, now: Date) -> Bool {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return false }
        notes[i].text = text
        notes[i].updatedAt = now
        return true
    }

    @discardableResult
    public mutating func delete(id: UUID) -> Bool {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return false }
        notes.remove(at: i)
        return true
    }
}
