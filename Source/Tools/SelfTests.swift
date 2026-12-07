import Foundation

@main
struct SelfTests {
    static func main() throws {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            guard condition() else { fatalError("FAIL: \(name)") }
            checks += 1
            print("PASS: \(name)")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("shiju-tests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("cards.json")
        let store = CardStore(fileURL: url)
        check(store.cards.isEmpty, "First launch starts empty")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let day = calendar.date(from: DateComponents(year: 2026, month: 11, day: 11))!
        let a = Clipping(text: "  让文字留下。\nKeep the whole sentence.  ", source: "随记", createdAt: day.addingTimeInterval(60))
        let b = Clipping(text: "A café in the morning.", source: "Another book", createdAt: day.addingTimeInterval(-60))
        try store.save(a); try store.save(b)
        check(store.cards.count == 2, "Create multiple cards")
        check(store.cards.first!.text == "让文字留下。\nKeep the whole sentence.", "Trim outer whitespace; preserve paragraphs")
        let loaded = CardStore(fileURL: url)
        check(loaded.cards.count == 2, "Persistence across restart")
        let dateResults = CardQuery.filter(loaded.cards, query: "", day: day, calendar: calendar)
        check(dateResults.count == 1 && dateResults[0].id == a.id, "Local midnight boundary")
        check(CardQuery.filter(loaded.cards, query: "文字", day: nil).first?.id == a.id, "Chinese full-text search")
        check(CardQuery.filter(loaded.cards, query: "CAFE", day: day).first?.id == b.id, "Case/diacritic-insensitive search crosses date filter")
        check(CardQuery.filter(loaded.cards, query: "Another book", day: nil).first?.text == b.text, "Source search returns full original sentence")
        check(CardQuery.filter(loaded.cards, query: "  \n", day: day, calendar: calendar).count == 1, "Whitespace query acts as no query")
        var edited = loaded.cards.first(where: { $0.id == a.id })!
        edited.text = "修改后的完整句子"; try loaded.save(edited)
        check(loaded.cards.count == 2 && loaded.cards.first(where: { $0.id == a.id })?.text == edited.text, "Edit preserves identity")
        check(FileManager.default.fileExists(atPath: directory.appendingPathComponent("cards.previous.json").path), "Automatic previous-version backup exists")
        let backup = try CardStore.encode(loaded.cards)
        let restored = CardStore(fileURL: nil)
        let added = try restored.importBackup(backup)
        check(added == 2 && restored.cards.count == 2, "Backup import restores cards")
        let repeated = try restored.importBackup(backup)
        check(repeated == 0 && restored.cards.count == 2, "Import is idempotent")
        var older = edited; older.text = "Old version"; older.updatedAt = .distantPast
        try restored.importBackup(CardStore.encode([older]))
        check(restored.cards.first(where: { $0.id == a.id })?.text == edited.text, "Older imports cannot overwrite newer cards")
        do { try restored.save(Clipping(text: " \n ")); fatalError("Accepted blank text") } catch { checks += 1; print("PASS: Reject blank cards") }
        do { try restored.importBackup(Data("invalid".utf8)); fatalError("Accepted bad backup") } catch { check(restored.cards.count == 2, "Invalid import does not mutate content") }
        do { _ = try CardStore.decode(CardStore.encode([a, a])); fatalError("Accepted duplicates") } catch { checks += 1; print("PASS: Reject duplicate identities") }
        try restored.delete(restored.cards[0]); check(restored.cards.count == 1, "Delete removes only selected card")
        let corruptURL = directory.appendingPathComponent("corrupt.json")
        let invalid = Data("corrupt original".utf8); try invalid.write(to: corruptURL)
        let corrupt = CardStore(fileURL: corruptURL)
        check(corrupt.loadFailed && corrupt.errorMessage != nil, "Corrupt storage reports an error")
        do { try corrupt.save(a); fatalError("Overwrote corrupt original") } catch { let bytes = try Data(contentsOf: corruptURL); check(bytes == invalid, "Corrupt original remains untouched") }
        try corrupt.importBackup(backup)
        check(!corrupt.loadFailed && corrupt.cards.count == 2, "Valid backup recovers unreadable storage")
        let recoveryFiles = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("cards.unreadable-") }
        check(recoveryFiles.count == 1, "Recovery retains unreadable original")
        let preserved = try Data(contentsOf: recoveryFiles[0])
        check(preserved == invalid, "Recovery copy matches original bytes")
        let blocker = directory.appendingPathComponent("not-a-folder")
        try Data("block".utf8).write(to: blocker)
        let failed = CardStore(fileURL: blocker.appendingPathComponent("cards.json"))
        do { try failed.save(a); fatalError("Write should fail") } catch { check(failed.cards.isEmpty, "Failed disk write does not report an in-memory success") }
        check(Tags.parse("#阅读 #生活 ＃灵感,English，english;阅读") == ["阅读", "生活", "灵感", "english"], "Normalize mixed Chinese/English tags and deduplicate")
        check(Tags.parse(" # ＃ ,， \n").isEmpty, "Ignore empty tag delimiters")
        let taggedURL = directory.appendingPathComponent("tagged.json")
        let taggedStore = CardStore(fileURL: taggedURL)
        let taggedToday = Clipping(text: "Today I read a book.", tags: ["#阅读", "English"], createdAt: day.addingTimeInterval(60))
        let taggedYesterday = Clipping(text: "昨天也在阅读。", tags: ["阅读", "生活"], createdAt: day.addingTimeInterval(-60))
        let untagged = Clipping(text: "尚未分类", createdAt: day)
        try taggedStore.save(taggedToday); try taggedStore.save(taggedYesterday); try taggedStore.save(untagged)
        let taggedReloaded = CardStore(fileURL: taggedURL)
        check(taggedReloaded.cards.first(where: { $0.id == taggedToday.id })?.tags == ["阅读", "english"], "Tags survive restart")
        check(CardQuery.filter(taggedReloaded.cards, query: "", day: nil, tag: "阅读").count == 2, "Tag category spans all dates")
        check(CardQuery.filter(taggedReloaded.cards, query: "", day: day, tag: "阅读", calendar: calendar).count == 1, "Date and tag filters compose")
        check(CardQuery.filter(taggedReloaded.cards, query: "BOOK", day: nil, tag: "阅读").first?.id == taggedToday.id, "Search within tag returns matching full card")
        check(CardQuery.filter(taggedReloaded.cards, query: "BOOK", day: nil, tag: "生活").isEmpty, "Search does not leak other categories")
        check(CardQuery.filter(taggedReloaded.cards, query: "", day: nil, tag: "读").isEmpty, "Tag category uses exact matching")
        let catalog = Tags.catalog(taggedReloaded.cards)
        check(catalog.first(where: { $0.name == "阅读" })?.count == 2 && catalog.count == 3, "Tag catalog counts unique cards")
        let taggedRestored = CardStore(fileURL: nil)
        try taggedRestored.importBackup(CardStore.encode(taggedReloaded.cards))
        check(taggedRestored.cards.first(where: { $0.id == taggedYesterday.id })?.tags == ["阅读", "生活"], "Backup roundtrip preserves tags")
        var tagEdited = taggedRestored.cards.first(where: { $0.id == taggedToday.id })!
        tagEdited.tags = ["电影"]; try taggedRestored.save(tagEdited)
        check(CardQuery.filter(taggedRestored.cards, query: "", day: nil, tag: "english").isEmpty, "Editing tags removes stale category membership")
        check(Tags.catalog(taggedRestored.cards).allSatisfy { $0.name != "english" }, "Unused tag disappears from catalog")
        tagEdited.tags = []; try taggedRestored.save(tagEdited)
        check(taggedRestored.cards.first(where: { $0.id == taggedToday.id })?.tags == [], "All tags can be removed")
        let legacyData = Data("""
        {"version":1,"cards":[{"id":"12345678-1234-1234-1234-123456789012","text":"旧版的完整摘抄。","source":"旧版书名","createdAt":"2026-11-10T12:00:00Z","updatedAt":"2026-11-10T12:00:00Z"}]}
        """.utf8)
        let legacyURL = directory.appendingPathComponent("legacy.json")
        try legacyData.write(to: legacyURL)
        let legacyStore = CardStore(fileURL: legacyURL)
        check(!legacyStore.loadFailed && legacyStore.cards[0].tags.isEmpty, "v1 archive without tags loads safely")
        var migrated = legacyStore.cards[0]; migrated.tags = ["阅读"]; try legacyStore.save(migrated)
        let migratedStore = CardStore(fileURL: legacyURL)
        check(migratedStore.cards[0].text == "旧版的完整摘抄。" && migratedStore.cards[0].tags == ["阅读"], "v1 migration preserves content and saves new tags")
        try migratedStore.importBackup(legacyData)
        check(migratedStore.cards[0].tags == ["阅读"], "Importing an older v1 backup does not erase newer tags")
        let futureData = Data("{\"version\":3,\"cards\":[]}".utf8)
        do { _ = try CardStore.decode(futureData); fatalError("Accepted future format") } catch { checks += 1; print("PASS: Reject unsupported future archive") }
        print("\n\(checks) checks passed.")
    }
}
