import Foundation
import Combine

struct Clipping: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var source: String = ""
    var tags: [String] = []
    var createdAt = Date()
    var updatedAt = Date()

    enum CodingKeys: String, CodingKey { case id, text, source, tags, createdAt, updatedAt }

    init(id: UUID = UUID(), text: String, source: String = "", tags: [String] = [], createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id; self.text = text; self.source = source
        self.tags = Tags.normalize(tags); self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        text = try values.decode(String.self, forKey: .text)
        source = try values.decode(String.self, forKey: .source)
        tags = Tags.normalize(try values.decodeIfPresent([String].self, forKey: .tags) ?? [])
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
    }
}

struct Archive: Codable {
    var version = 2
    var cards: [Clipping]
}

enum Tags {
    static func parse(_ text: String) -> [String] { normalize([text]) }
    static func normalize(_ values: [String]) -> [String] {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "#＃,，;；、"))
        var seen = Set<String>()
        return values.flatMap { $0.components(separatedBy: separators) }.compactMap { token in
            let value = token.precomposedStringWithCanonicalMapping.lowercased()
            guard !value.isEmpty, seen.insert(value).inserted else { return nil }
            return value
        }
    }
    static func catalog(_ cards: [Clipping]) -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for card in cards { for tag in normalize(card.tags) { counts[tag, default: 0] += 1 } }
        return counts.map { (name: $0.key, count: $0.value) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

enum StoreFailure: LocalizedError {
    case unsupportedVersion, invalidCards, unreadable
    var errorDescription: String? {
        switch self {
        case .unsupportedVersion: return "这份备份来自更新的版本，请先更新拾句。"
        case .invalidCards: return "备份中存在空白摘抄或重复编号，未导入任何内容。"
        case .unreadable: return "无法读取原有数据。为保护内容，已暂停保存。请先检查数据文件或从备份恢复。"
        }
    }
}

enum CardQuery {
    static func filter(_ cards: [Clipping], query: String, day: Date?, tag: String? = nil, calendar: Calendar = .current) -> [Clipping] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return cards.filter { card in
            if let tag = tag, !card.tags.contains(tag) { return false }
            if !needle.isEmpty {
                return card.text.localizedStandardContains(needle) || card.source.localizedStandardContains(needle)
            }
            return day.map { calendar.isDate(card.createdAt, inSameDayAs: $0) } ?? true
        }.sorted { $0.createdAt > $1.createdAt }
    }
}

final class CardStore: ObservableObject {
    @Published private(set) var cards: [Clipping] = []
    @Published var errorMessage: String?
    private(set) var loadFailed = false
    let fileURL: URL?

    init(fileURL: URL? = CardStore.defaultURL, demo: Bool = false) {
        self.fileURL = demo ? nil : fileURL
        if demo { cards = Self.examples; return }
        guard let url = self.fileURL, FileManager.default.fileExists(atPath: url.path) else { return }
        do { cards = try Self.decode(Data(contentsOf: url)) }
        catch { loadFailed = true; errorMessage = "\(StoreFailure.unreadable.localizedDescription)\n\n\(error.localizedDescription)" }
    }

    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shiju", isDirectory: true).appendingPathComponent("cards.json")
    }

    static func decode(_ data: Data) throws -> [Clipping] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(Archive.self, from: data)
        guard (1...2).contains(archive.version) else { throw StoreFailure.unsupportedVersion }
        guard Set(archive.cards.map(\.id)).count == archive.cards.count,
              archive.cards.allSatisfy({ !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw StoreFailure.invalidCards }
        return archive.cards
    }

    static func encode(_ cards: [Clipping]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Archive(cards: cards))
    }

    private func commit(_ next: [Clipping]) throws {
        guard !loadFailed else { throw StoreFailure.unreadable }
        if let url = fileURL {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try Self.encode(next)
            // Preserve the last valid on-disk version before replacing it atomically.
            if FileManager.default.fileExists(atPath: url.path) {
                let previous = try Data(contentsOf: url)
                _ = try Self.decode(previous)
                try previous.write(to: url.deletingLastPathComponent().appendingPathComponent("cards.previous.json"), options: .atomic)
            }
            try data.write(to: url, options: .atomic)
        }
        cards = next
    }

    func save(_ input: Clipping) throws {
        var card = input
        card.text = card.text.trimmingCharacters(in: .whitespacesAndNewlines)
        card.source = card.source.trimmingCharacters(in: .whitespacesAndNewlines)
        card.tags = Tags.normalize(card.tags)
        guard !card.text.isEmpty else { throw StoreFailure.invalidCards }
        card.updatedAt = Date()
        var next = cards
        if let index = next.firstIndex(where: { $0.id == card.id }) { next[index] = card }
        else { next.append(card) }
        try commit(next)
    }

    func delete(_ card: Clipping) throws { try commit(cards.filter { $0.id != card.id }) }

    @discardableResult
    func importBackup(_ data: Data) throws -> Int {
        let imported = try Self.decode(data)
        if loadFailed, let url = fileURL {
            // Recovery never overwrites the unreadable original without retaining its bytes.
            let original = try Data(contentsOf: url)
            let recoveryCopy = url.deletingLastPathComponent().appendingPathComponent("cards.unreadable-\(UUID().uuidString).json")
            try original.write(to: recoveryCopy, options: .atomic)
            try Self.encode(imported).write(to: url, options: .atomic)
            loadFailed = false
            cards = imported
            errorMessage = nil
            return imported.count
        }
        var merged = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
        var added = 0
        for card in imported {
            if let current = merged[card.id] {
                if card.updatedAt > current.updatedAt { merged[card.id] = card }
            } else { merged[card.id] = card; added += 1 }
        }
        try commit(Array(merged.values))
        return added
    }

    static var examples: [Clipping] {
        let today = Calendar.current.startOfDay(for: Date())
        let samples = [
            ("把那些让你停留片刻的句子，\n留在这里。", "拾句 · 使用示例"),
            ("There is a quiet kind of joy in noticing the small things.", "A little reminder · 示例"),
            ("窗外的树影挪了一寸，\n书页上的下午就深了一点。", "午后随记 · 示例"),
            ("Leave a little room in your day for something beautiful.", "Notes to self · 示例"),
            ("不必记住整本书。\n有时，一句话就足够照亮今天。", "阅读笔记 · 示例"),
            ("慢慢读，慢慢想。\n让喜欢的文字，有一个可以回来的地方。", "关于阅读 · 示例")
        ]
        return samples.enumerated().map { index, item in
            let date = today.addingTimeInterval(Double(12 - index) * 3600)
            return Clipping(text: item.0, source: item.1, tags: index % 2 == 0 ? ["阅读", "灵感"] : ["生活", "english"], createdAt: date, updatedAt: date)
        } + [Clipping(text: "Yesterday is another page worth keeping.", source: "昨日 · 示例", tags: ["阅读"], createdAt: today.addingTimeInterval(-86400))]
    }
}
