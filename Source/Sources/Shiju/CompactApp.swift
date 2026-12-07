import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum Ink {
    static let accent = Color(red: 0.31, green: 0.40, blue: 0.32)
    static let muted = Color(red: 0.51, green: 0.53, blue: 0.48)
    static func background(_ dark: Bool) -> Color { dark ? Color(red: 0.105, green: 0.116, blue: 0.105) : Color(red: 0.973, green: 0.969, blue: 0.949) }
    static func paper(_ dark: Bool) -> Color { dark ? Color(red: 0.16, green: 0.175, blue: 0.16) : Color(red: 0.998, green: 0.994, blue: 0.981) }
    static func typeface(_ size: CGFloat, serif: Bool) -> Font {
        if !serif { return .system(size: size) }
        let descriptor = NSFontDescriptor(name: "Georgia", size: size).addingAttributes([.cascadeList: [NSFontDescriptor(name: "Songti SC", size: size)]])
        return Font(NSFont(descriptor: descriptor, size: size) ?? NSFont.systemFont(ofSize: size))
    }
}

extension Date {
    func label(_ format: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = format
        return f.string(from: self)
    }
}

// Override a restored large v1 window once per launch. The user can still resize it.
struct CompactWindow: NSViewRepresentable {
    final class Anchor: NSView {
        private var configured = false
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window = window, !configured else { return }
            configured = true
            DispatchQueue.main.async {
                window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: 840, height: 576)), display: true)
                window.center()
            }
        }
    }
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ nsView: Anchor, context: Context) { }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotificationCenter.default.post(name: .showToday, object: nil); return true
    }
}

@main
struct ShijuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var store = CardStore(demo: CommandLine.arguments.contains("--demo") || Bundle.main.bundleIdentifier?.hasSuffix(".demo") == true)
    var body: some Scene {
        Window("拾句", id: "compact-main") {
            DeskView().environmentObject(store).frame(minWidth: 560, minHeight: 440).background(CompactWindow())
        }.defaultSize(width: 840, height: 576).windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) { Button("新建摘抄") { NotificationCenter.default.post(name: .newClipping, object: nil) }.keyboardShortcut("n") }
            CommandGroup(after: .textEditing) {
                Button("搜索摘抄") { NotificationCenter.default.post(name: .findClipping, object: nil) }.keyboardShortcut("f")
                Button("回到今日") { NotificationCenter.default.post(name: .showToday, object: nil) }.keyboardShortcut("t", modifiers: [.command, .shift])
            }
        }
    }
}
extension Notification.Name {
    static let newClipping = Notification.Name("shiju.new")
    static let findClipping = Notification.Name("shiju.find")
    static let showToday = Notification.Name("shiju.today")
}

struct ToolIcon: View {
    let symbol: String
    let label: String
    var active = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .regular)).frame(width: 32, height: 32)
                .foregroundColor(active ? Ink.accent : .secondary)
                .background(active ? Ink.accent.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

struct DeskView: View {
    @EnvironmentObject private var store: CardStore
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("appearance") private var appearance = "light"
    @AppStorage("serif") private var serif = true
    @AppStorage("compactTextSize") private var textSize = 19.0
    @State private var mode = "today"
    @State private var selectedDay = Date()
    @State private var month = Date()
    @State private var selectedTag: String?
    @State private var query = ""
    @State private var showSearch = false
    @State private var showCalendar = false
    @State private var showTags = false
    @State private var settings = false
    @State private var draft: Clipping?
    @State private var pendingDelete: Clipping?
    @State private var notice: String?
    @State private var currentDate = Date()
    @FocusState private var searchFocused: Bool
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    private var dark: Bool { appearance == "dark" || (appearance == "system" && colorScheme == .dark) }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var day: Date? { mode == "all" || selectedTag != nil ? nil : (mode == "today" ? currentDate : selectedDay) }
    private var results: [Clipping] { CardQuery.filter(store.cards, query: query, day: day, tag: selectedTag) }
    private var collectionKey: String { [mode, day?.label("yyyy-MM-dd") ?? "all", selectedTag ?? "", query, results.first?.id.uuidString ?? "empty"].joined(separator: "|") }
    private var title: String {
        if let tag = selectedTag { return "#" + tag }
        if searching { return "找到的句子" }
        return mode == "all" ? "所有摘抄" : (mode == "today" ? "今日拾句" : selectedDay.label("M月d日"))
    }
    private var subtitle: String {
        if selectedTag != nil { return searching ? "标签内搜索 · 全部日期" : "按标签收藏 · 全部日期" }
        return searching || mode == "all" ? "那些值得留下的片刻" : (day ?? currentDate).label("yyyy.MM.dd  EEEE")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            toolbar.padding(.top, 12).padding(.bottom, 17)
            if showSearch { searchBar.padding(.bottom, 16).transition(.opacity.combined(with: .move(edge: .top))) }
            HStack(alignment: .center, spacing: 14) {
                Text(title).font(Ink.typeface(26, serif: true)).lineLimit(1).help(title)
                VStack(alignment: .leading, spacing: 4) {
                    Text(subtitle).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                    if mode != "today" || selectedTag != nil || searching { Button("回到今天", action: goToday).buttonStyle(.plain).font(.system(size: 10)).foregroundColor(Ink.accent) }
                }
                Spacer(minLength: 4)
                Text("\(results.count) 笺").font(.system(size: 11)).foregroundColor(.secondary)
            }.padding(.bottom, 17)
            Rectangle().fill(Ink.muted.opacity(0.16)).frame(height: 1)
            if results.isEmpty { emptyState.frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                        ForEach(results) { card in
                            QuoteCard(card: card, query: query, showDate: searching || mode == "all" || selectedTag != nil, dark: dark, serif: serif, textSize: textSize, edit: { draft = card }, delete: { pendingDelete = card }, copy: { copyCard(card) }, selectTag: chooseTag)
                        }
                    }.padding(.vertical, 18).padding(.horizontal, 1)
                }.id(collectionKey)
            }
            HStack { Text(notice ?? "一句一笺 · 慢慢积攒").lineLimit(1); Spacer(); Text(store.fileURL == nil ? "演示模式" : "仅保存在此 Mac") }
                .font(.system(size: 9)).foregroundColor(.secondary.opacity(0.8)).padding(.top, 8).padding(.bottom, 13)
        }
        .padding(.horizontal, 24).background(Ink.background(dark)).tint(Ink.accent)
        .preferredColorScheme(appearance == "system" ? nil : (appearance == "dark" ? .dark : .light))
        .sheet(item: $draft) { card in
            EditorView(card: card, isNew: !store.cards.contains(where: { $0.id == card.id }), serif: serif, dark: dark) { saved in
                do {
                    try store.save(saved); selectedDay = saved.createdAt; month = saved.createdAt
                    mode = Calendar.current.isDateInToday(saved.createdAt) ? "today" : "date"
                    selectedTag = nil; query = ""; showSearch = false
                    return nil
                } catch { return error.localizedDescription }
            }
        }
        .alert("未能完成操作", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("好", role: .cancel) { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
        .alert("删除这张卡片？", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let card = pendingDelete { do { try store.delete(card) } catch { store.errorMessage = error.localizedDescription } }; pendingDelete = nil
            }
        } message: { Text("删除后将从摘抄集中移除。") }
        .onReceive(NotificationCenter.default.publisher(for: .newClipping)) { _ in if draft == nil { newCard() } }
        .onReceive(NotificationCenter.default.publisher(for: .findClipping)) { _ in if draft == nil { openSearch() } }
        .onReceive(NotificationCenter.default.publisher(for: .showToday)) { _ in if draft == nil { goToday() } }
        .onReceive(clock) { currentDate = $0 }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in currentDate = Date() }
    }

    private var toolbar: some View {
        HStack(spacing: 7) {
            Button(action: goToday) { HStack(spacing: 7) { Image(systemName: "quote.opening").font(.system(size: 16)); Text("拾句").font(Ink.typeface(18, serif: true)).tracking(2) }.foregroundColor(Ink.accent) }
                .buttonStyle(.plain).help("回到今日首页").accessibilityLabel("拾句，回到今日首页")
            Spacer()
            ToolIcon(symbol: "calendar", label: "日期溯源", active: showCalendar || mode == "date") { showTags = false; settings = false; showCalendar.toggle() }
                .popover(isPresented: $showCalendar, arrowEdge: .bottom) { calendar.padding(20).frame(width: 280) }
            ToolIcon(symbol: "magnifyingglass", label: "全文搜索 ⌘F", active: showSearch) { if showSearch { closeSearch() } else { openSearch() } }
            ToolIcon(symbol: "number", label: "标签分类", active: showTags || selectedTag != nil) { showCalendar = false; settings = false; showTags.toggle() }
                .popover(isPresented: $showTags, arrowEdge: .bottom) { tagPicker }
            ToolIcon(symbol: "slider.horizontal.3", label: "外观与备份", active: settings) { showCalendar = false; showTags = false; settings.toggle() }
                .popover(isPresented: $settings, arrowEdge: .bottom) { settingsView }
            Rectangle().fill(Ink.muted.opacity(0.2)).frame(width: 1, height: 16).padding(.horizontal, 6)
            Button(action: newCard) { Image(systemName: "plus").font(.system(size: 16, weight: .medium)).frame(width: 34, height: 32).foregroundColor(.white).background(Ink.accent, in: RoundedRectangle(cornerRadius: 10)) }
                .buttonStyle(.plain).help("新建摘抄 ⌘N").accessibilityLabel("新建摘抄")
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundColor(.secondary)
            TextField(selectedTag == nil ? "搜索全部日期的句子或出处" : "在当前标签中搜索句子或出处", text: $query)
                .textFieldStyle(.plain).font(.system(size: 12)).focused($searchFocused).onExitCommand(perform: closeSearch)
            Button(action: closeSearch) { Image(systemName: "xmark").font(.system(size: 10)).frame(width: 22, height: 24) }.buttonStyle(.plain).foregroundColor(.secondary).help("收起搜索").accessibilityLabel("收起搜索")
        }.padding(.horizontal, 12).frame(height: 36).background(Ink.paper(dark), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.muted.opacity(0.18)))
    }

    private var calendar: some View {
        VStack(spacing: 14) {
            HStack {
                Text(month.label("yyyy年 M月")).font(.system(size: 13, weight: .medium)); Spacer()
                Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 24) }.help("上个月")
                Button { shiftMonth(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 24) }.help("下个月")
            }.buttonStyle(.plain).font(.system(size: 11))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 5) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { label in Text(label).font(.system(size: 10)).foregroundColor(.secondary).frame(height: 18) }
                ForEach(0..<42, id: \.self) { index in calendarCell(index) }
            }
            Divider()
            HStack { Button("今天", action: goToday); Spacer(); Button("全部摘抄") { mode = "all"; selectedTag = nil; closeSearch(); showCalendar = false } }.buttonStyle(.plain).font(.system(size: 11)).foregroundColor(Ink.accent)
            Text("圆点标记有摘抄的日子").font(.system(size: 9)).foregroundColor(.secondary)
        }
    }
    private func calendarCell(_ index: Int) -> some View {
        let cal = Calendar.current
        let start = cal.date(from: cal.dateComponents([.year, .month], from: month))!
        let offset = (cal.component(.weekday, from: start) + 5) % 7
        let date = cal.date(byAdding: .day, value: index - offset, to: start)!
        let inMonth = cal.isDate(date, equalTo: month, toGranularity: .month)
        let selected = !searching && selectedTag == nil && mode != "all" && cal.isDate(date, inSameDayAs: day ?? currentDate)
        let hasCards = store.cards.contains { cal.isDate($0.createdAt, inSameDayAs: date) }
        return Button {
            selectedDay = date; month = date; mode = cal.isDateInToday(date) ? "today" : "date"; selectedTag = nil; closeSearch(); showCalendar = false
        } label: {
            VStack(spacing: 3) {
                Text("\(cal.component(.day, from: date))").font(.system(size: 12, weight: selected ? .medium : .regular))
                Circle().fill(hasCards ? (selected ? Color.white : Ink.accent) : .clear).frame(width: 3, height: 3)
            }.frame(maxWidth: .infinity).frame(height: 29)
                .foregroundColor(selected ? .white : (inMonth ? .primary : .secondary.opacity(0.4)))
                .background(selected ? Ink.accent : .clear, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).accessibilityLabel(date.label("yyyy年M月d日") + (hasCards ? "，有摘抄" : ""))
    }

    private var tagPicker: some View {
        let catalog = Tags.catalog(store.cards)
        return VStack(alignment: .leading, spacing: 14) {
            HStack { Text("标签集").font(Ink.typeface(20, serif: true)); Spacer(); Text("\(catalog.count) 个标签").font(.system(size: 10)).foregroundColor(.secondary) }
            if catalog.isEmpty {
                Text("新建摘抄时写下 #阅读 或 #灵感，\n就能在这里按标签重逢。").font(.system(size: 12)).lineSpacing(5).foregroundColor(.secondary).padding(.vertical, 15)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(catalog, id: \.name) { item in
                            Button { chooseTag(item.name) } label: {
                                HStack { Text("#").foregroundColor(Ink.muted); Text(item.name).lineLimit(1); Spacer(); Text("\(item.count)").foregroundColor(.secondary) }
                                    .font(.system(size: 12)).padding(10).background(selectedTag == item.name ? Ink.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                            }.buttonStyle(.plain).help("#\(item.name) · \(item.count) 张卡片")
                        }
                    }
                }.frame(height: min(CGFloat(catalog.count) * 40, 240))
            }
            Divider()
            Button("查看所有摘抄") { mode = "all"; selectedTag = nil; closeSearch(); showTags = false }.buttonStyle(.plain).font(.system(size: 11)).foregroundColor(Ink.accent)
        }.padding(20).frame(width: 255)
    }
    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: searching ? "magnifyingglass" : "quote.opening").font(.system(size: 24, weight: .light)).foregroundColor(Ink.muted.opacity(0.7))
            Text(searching ? "还没有找到这句话" : (mode == "today" && selectedTag == nil ? "留住今天的第一句话" : "这里还没有摘抄")).font(Ink.typeface(22, serif: true))
            Text(searching ? "试试更短的关键词。" : "一行文字，一点心动。").font(.system(size: 11)).foregroundColor(.secondary)
            if !searching { Button("写下一句", action: newCard).buttonStyle(.plain).font(.system(size: 12)).foregroundColor(Ink.accent).padding(.top, 6) }
        }
    }
    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("阅读与外观").font(.system(size: 15, weight: .medium))
            Picker("配色", selection: $appearance) { Text("浅色").tag("light"); Text("深色").tag("dark"); Text("跟随系统").tag("system") }.pickerStyle(.segmented)
            Toggle("书卷字体 · 宋体 / Georgia", isOn: $serif)
            VStack(alignment: .leading, spacing: 7) { Text("卡片字号  \(Int(textSize))").font(.system(size: 11)); Slider(value: $textSize, in: 16...26, step: 1) }
            Divider()
            Text("数据备份").font(.system(size: 13, weight: .medium))
            Text("仅保存在这台 Mac。导入会合并卡片和标签，同一张卡片保留较新的版本。").font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack { Button("导出备份…", action: exportBackup); Button("导入备份…", action: importBackup) }
        }.padding(20).frame(width: 285)
    }
    private func shiftMonth(_ amount: Int) { month = Calendar.current.date(byAdding: .month, value: amount, to: month)! }
    private func openSearch() { showCalendar = false; showTags = false; settings = false; withAnimation(.easeInOut(duration: 0.16)) { showSearch = true }; DispatchQueue.main.async { searchFocused = true } }
    private func closeSearch() { query = ""; searchFocused = false; withAnimation(.easeInOut(duration: 0.16)) { showSearch = false } }
    private func goToday() { currentDate = Date(); mode = "today"; month = currentDate; selectedTag = nil; closeSearch(); showCalendar = false; showTags = false; settings = false; notice = nil }
    private func chooseTag(_ tag: String) { selectedTag = tag; mode = "all"; closeSearch(); showTags = false; showCalendar = false; notice = nil }
    private func newCard() { showCalendar = false; showTags = false; settings = false; draft = Clipping(text: "", tags: selectedTag.map { [$0] } ?? []); searchFocused = false }
    private func copyCard(_ card: Clipping) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(card.text, forType: .string); notice = "完整句子已复制" }
    private func exportBackup() {
        settings = false
        let panel = NSSavePanel(); panel.allowedContentTypes = [.json]; panel.nameFieldStringValue = "拾句备份-\(Date().label("yyyy-MM-dd")).json"
        if panel.runModal() == .OK, let url = panel.url { do { try CardStore.encode(store.cards).write(to: url, options: .atomic); notice = "备份已导出" } catch { store.errorMessage = error.localizedDescription } }
    }
    private func importBackup() {
        settings = false
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { do { let count = try store.importBackup(Data(contentsOf: url)); notice = "导入完成，新增 \(count) 张卡片" } catch { store.errorMessage = error.localizedDescription } }
    }
}

struct TagFlow: Layout {
    var spacing: CGFloat = 6
    private func positions(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []; var x: CGFloat = 0; var y: CGFloat = 0; var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: min(width, 180), height: nil))
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            points.append(CGPoint(x: x, y: y)); x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
        return (points, CGSize(width: width, height: y + rowHeight))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { positions(subviews, width: max(1, proposal.width ?? 320)).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = positions(subviews, width: bounds.width)
        for (index, view) in subviews.enumerated() { view.place(at: CGPoint(x: bounds.minX + layout.points[index].x, y: bounds.minY + layout.points[index].y), proposal: ProposedViewSize(width: min(bounds.width, 180), height: nil)) }
    }
}
struct TagPill: View {
    let tag: String
    var body: some View { Text("#" + tag).font(.system(size: 10)).lineLimit(1).padding(.horizontal, 8).padding(.vertical, 4).foregroundColor(Ink.accent).background(Ink.accent.opacity(0.08), in: Capsule()).help("#" + tag) }
}

struct QuoteCard: View {
    let card: Clipping
    let query: String
    let showDate: Bool
    let dark: Bool
    let serif: Bool
    let textSize: Double
    let edit: () -> Void
    let delete: () -> Void
    let copy: () -> Void
    let selectTag: (String) -> Void
    @State private var hovering = false
    private var markedText: AttributedString {
        var result = AttributedString(card.text)
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return result }
        var start = card.text.startIndex
        while start < card.text.endIndex, let range = card.text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive], range: start..<card.text.endIndex) {
            if let a = AttributedString.Index(range.lowerBound, within: result), let b = AttributedString.Index(range.upperBound, within: result) { result[a..<b].backgroundColor = Color.yellow.opacity(0.28) }; start = range.upperBound
        }
        return result
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "quote.opening").font(.system(size: 15)).foregroundColor(Ink.muted.opacity(0.5)); Spacer()
                Menu { Button("编辑摘抄", action: edit); Button("复制完整句子", action: copy); Divider(); Button("删除卡片", role: .destructive, action: delete) } label: { Image(systemName: "ellipsis").font(.system(size: 13)).frame(width: 24, height: 18) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundColor(.secondary).accessibilityLabel("卡片操作")
            }.padding(.bottom, 13)
            Text(markedText).font(Ink.typeface(textSize, serif: serif)).lineSpacing(7).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            if !card.source.isEmpty { Text("— " + card.source).font(.system(size: 10)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 15) }
            Spacer(minLength: 17)
            if !card.tags.isEmpty { TagFlow { ForEach(card.tags, id: \.self) { tag in Button { selectTag(tag) } label: { TagPill(tag: tag) }.buttonStyle(.plain).accessibilityLabel("查看标签 " + tag) } }.padding(.bottom, 12) }
            HStack {
                Text(card.createdAt.label(showDate ? "yyyy.MM.dd · HH:mm" : "HH:mm")).font(.system(size: 9, design: .monospaced)).foregroundColor(.secondary.opacity(0.8)); Spacer()
                Button(action: edit) { Image(systemName: "square.and.pencil").font(.system(size: 11)) }.buttonStyle(.plain).foregroundColor(Ink.muted).help("编辑摘抄").accessibilityLabel("编辑摘抄")
            }
        }.padding(20).frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
            .background(Ink.paper(dark), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.muted.opacity(hovering ? 0.30 : 0.13), lineWidth: 1))
            .shadow(color: .black.opacity(dark ? 0.08 : 0.02), radius: 5, x: 0, y: 2).onHover { hovering = $0 }
            .contextMenu { Button("编辑摘抄", action: edit); Button("复制完整句子", action: copy); Button("删除卡片", role: .destructive, action: delete) }
    }
}

struct EditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State var card: Clipping
    let isNew: Bool
    let serif: Bool
    let dark: Bool
    let save: (Clipping) -> String?
    @State private var tagInput = ""
    @State private var saveError: String?
    @State private var original: Clipping?
    @State private var discard = false
    @FocusState private var focused: Bool
    private var changed: Bool { original.map { $0 != card || $0.tags != Tags.parse(tagInput) } ?? false }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(isNew ? "拾起一句话" : "再读这句话").font(Ink.typeface(23, serif: true)); Spacer()
                Button(action: cancel) { Image(systemName: "xmark").font(.system(size: 11)).frame(width: 24, height: 24) }.buttonStyle(.plain).accessibilityLabel("关闭编辑")
            }.padding(.bottom, 3)
            ZStack(alignment: .topLeading) {
                if card.text.isEmpty { Text("写下或粘贴你想收藏的句子……").font(Ink.typeface(18, serif: serif)).foregroundColor(.secondary.opacity(0.55)).padding(.horizontal, 6).padding(.top, 8).allowsHitTesting(false) }
                TextEditor(text: $card.text).font(Ink.typeface(18, serif: serif)).lineSpacing(7).scrollContentBackground(.hidden).focused($focused).accessibilityLabel("摘抄正文")
            }.padding(12).frame(height: 155).background(Ink.paper(dark), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.muted.opacity(0.16)))
            HStack(spacing: 10) { Image(systemName: "text.quote").foregroundColor(.secondary); TextField("出处 · 作者、书名，或留白", text: $card.source).textFieldStyle(.plain).accessibilityLabel("出处") }.font(.system(size: 11)).padding(10).background(Ink.paper(dark), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) { Image(systemName: "number").foregroundColor(Ink.muted); TextField("标签 · #阅读 #生活 #灵感", text: $tagInput).textFieldStyle(.plain).accessibilityLabel("标签") }.font(.system(size: 12)).padding(10).background(Ink.paper(dark), in: RoundedRectangle(cornerRadius: 8))
                Text("用 #、空格或逗号分隔 · \(Tags.parse(tagInput).count) 个标签").font(.system(size: 9)).foregroundColor(.secondary)
            }
            HStack { DatePicker("归档日期", selection: $card.createdAt, displayedComponents: [.date]).datePickerStyle(.field).font(.system(size: 11)).environment(\.locale, Locale(identifier: "zh_CN")); Spacer(); Text("\(card.text.count) 字符").font(.system(size: 10)).foregroundColor(.secondary) }
            HStack {
                Text("⌘ Return 保存").font(.system(size: 9)).foregroundColor(.secondary); Spacer()
                Button("取消", action: cancel).keyboardShortcut(.cancelAction)
                Button("保存卡片") { var saved = card; saved.tags = Tags.parse(tagInput); saveError = save(saved); if saveError == nil { dismiss() } }
                    .keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent).tint(Ink.accent).disabled(card.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(.top, 5)
        }.padding(22).frame(width: 480).background(Ink.background(dark)).interactiveDismissDisabled(changed)
            .onAppear { original = card; tagInput = card.tags.map { "#" + $0 }.joined(separator: " "); focused = true }
            .alert("未能保存卡片", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) { Button("继续编辑", role: .cancel) { saveError = nil } } message: { Text(saveError ?? "") }
            .alert("放弃尚未保存的修改？", isPresented: $discard) { Button("继续编辑", role: .cancel) { }; Button("放弃修改", role: .destructive) { dismiss() } } message: { Text("这次修改还没有保存到卡片。") }
    }
    private func cancel() { if changed { discard = true } else { dismiss() } }
}
