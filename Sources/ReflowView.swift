import SwiftUI
import PDFKit
import CryptoKit

struct Paragraph: Identifiable {
    var id: String { hash }
    var page: Int
    var text: String
    var hash: String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

enum PaperText {
    static func paragraphs(from document: PDFDocument) -> [Paragraph] {
        var result: [Paragraph] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index), let raw = page.string else { continue }
            for chunk in split(raw) {
                result.append(Paragraph(page: index + 1, text: chunk))
            }
        }
        return result
    }

    static func split(_ raw: String) -> [String] {
        var paragraphs: [String] = []
        var current = ""
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !current.isEmpty { paragraphs.append(current); current = "" }
                continue
            }
            if current.hasSuffix("-") {
                current = String(current.dropLast()) + trimmed
            } else if current.isEmpty {
                current = trimmed
            } else {
                current += " " + trimmed
            }
            // 行尾句号且下一段较长时粗略断段
            if trimmed.hasSuffix(".") && current.count > 600 {
                paragraphs.append(current); current = ""
            }
        }
        if !current.isEmpty { paragraphs.append(current) }
        return paragraphs.filter { $0.count > 2 }
    }

    static func contextText(from document: PDFDocument, maxChars: Int = 14000) -> String {
        var parts: [String] = []
        var total = 0
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index), let text = page.string else { continue }
            let piece = "[第\(index + 1)页]\n" + text
            if total + piece.count > maxChars {
                parts.append(String(piece.prefix(max(0, maxChars - total))))
                break
            }
            parts.append(piece)
            total += piece.count
        }
        return parts.joined(separator: "\n\n")
    }
}

struct ReflowView: View {
    let paper: PaperItem
    @Environment(\.dismiss) private var dismiss
    @State private var paragraphs: [Paragraph] = []
    @State private var translations: [String: String] = [:]
    @State private var showTranslation = true
    @State private var fontSize: Double = 17
    @State private var translatingPage: Int?
    @State private var errorMessage: String?

    private var cacheURL: URL? {
        guard let fileName = paper.fileName else { return nil }
        return PaperStore.directory.appendingPathComponent(fileName + ".translations.json")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if paragraphs.isEmpty {
                        ContentUnavailableView("没有抽到文字",
                                               systemImage: "doc.text.magnifyingglass",
                                               description: Text("这篇 PDF 可能是扫描版，没有文字层，重排和逐段翻译用不了"))
                            .padding(.top, 60)
                    }
                    ForEach(groupedPages, id: \.page) { group in
                        HStack {
                            Text("第 \(group.page) 页").font(.headline).foregroundStyle(.secondary)
                            Spacer()
                            if showTranslation {
                                Button {
                                    Task { await translate(page: group.page) }
                                } label: {
                                    if translatingPage == group.page {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Label("翻译本页", systemImage: "character.bubble")
                                    }
                                }
                                .disabled(translatingPage != nil)
                            }
                        }
                        ForEach(group.items) { paragraph in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(paragraph.text)
                                    .font(.system(size: fontSize))
                                    .textSelection(.enabled)
                                if showTranslation, let translated = translations[paragraph.hash] {
                                    Text(translated)
                                        .font(.system(size: fontSize))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                        .padding(.leading, 10)
                                        .overlay(alignment: .leading) {
                                            Rectangle().fill(Color.accentColor.opacity(0.5)).frame(width: 3)
                                        }
                                }
                            }
                        }
                        Divider()
                    }
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding()
            }
            .navigationTitle("重排阅读")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Toggle("对照译文", isOn: $showTranslation)
                }
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 4) {
                        Button { fontSize = max(13, fontSize - 1) } label: { Image(systemName: "textformat.size.smaller") }
                        Button { fontSize = min(26, fontSize + 1) } label: { Image(systemName: "textformat.size.larger") }
                    }
                }
            }
            .alert("提示", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
            .task { load() }
        }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 560)
        #endif
    }

    private var groupedPages: [(page: Int, items: [Paragraph])] {
        Dictionary(grouping: paragraphs, by: \.page)
            .sorted { $0.key < $1.key }
            .map { (page: $0.key, items: $0.value) }
    }

    private func load() {
        guard let url = paper.fileURL, let document = PDFDocument(url: url) else { return }
        paragraphs = PaperText.paragraphs(from: document)
        if let cacheURL, let data = try? Data(contentsOf: cacheURL),
           let cached = try? JSONDecoder().decode([String: String].self, from: data) {
            translations = cached
        }
    }

    private func saveCache() {
        guard let cacheURL, let data = try? JSONEncoder().encode(translations) else { return }
        try? data.write(to: cacheURL)
    }

    private func translate(page: Int) async {
        let items = paragraphs.filter { $0.page == page && translations[$0.hash] == nil }
        guard !items.isEmpty else { return }
        translatingPage = page
        defer { translatingPage = nil }
        do {
            let results = try await AIService.translateParagraphs(items.map(\.text))
            for (item, translated) in zip(items, results) {
                translations[item.hash] = translated
            }
            saveCache()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
