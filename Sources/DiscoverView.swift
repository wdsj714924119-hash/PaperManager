import SwiftUI
import SwiftData

struct ArxivPaper: Identifiable, Hashable {
    var id: String { arxivID }
    var arxivID: String
    var title: String
    var authors: [String]
    var abstractText: String
    var published: Date?
    var pdfURL: URL?

    var year: Int {
        guard let published else { return 0 }
        return Calendar.current.component(.year, from: published)
    }
}

enum ArxivService {
    static func search(keyword: String, maxResults: Int = 30) async throws -> [ArxivPaper] {
        var components = URLComponents(string: "https://export.arxiv.org/api/query")!
        components.queryItems = [
            URLQueryItem(name: "search_query", value: "all:\"\(keyword)\""),
            URLQueryItem(name: "sortBy", value: "submittedDate"),
            URLQueryItem(name: "sortOrder", value: "descending"),
            URLQueryItem(name: "max_results", value: String(maxResults)),
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        return ArxivParser.parse(data)
    }
}

final class ArxivParser: NSObject, XMLParserDelegate {
    private var papers: [ArxivPaper] = []
    private var current: ArxivPaper?
    private var element = ""
    private var text = ""
    private var inAuthor = false

    static func parse(_ data: Data) -> [ArxivPaper] {
        let parser = ArxivParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.papers
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String]) {
        element = elementName
        text = ""
        if elementName == "entry" {
            current = ArxivPaper(arxivID: "", title: "", authors: [], abstractText: "", published: nil, pdfURL: nil)
        } else if elementName == "author" {
            inAuthor = true
        } else if elementName == "link", attributeDict["title"] == "pdf",
                  let href = attributeDict["href"] {
            current?.pdfURL = URL(string: href)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        switch elementName {
        case "entry":
            if let current, !current.arxivID.isEmpty { papers.append(current) }
            current = nil
        case "id":
            if current != nil, value.contains("/abs/") {
                var id = value.components(separatedBy: "/abs/").last ?? ""
                if let range = id.range(of: "v", options: .backwards),
                   id[range.upperBound...].allSatisfy({ $0.isNumber }) {
                    id = String(id[..<range.lowerBound])
                }
                current?.arxivID = id
            }
        case "title":
            if current != nil, !value.isEmpty { current?.title = value }
        case "summary":
            current?.abstractText = value
        case "published":
            current?.published = ISO8601DateFormatter().date(from: value)
        case "name":
            if inAuthor, !value.isEmpty { current?.authors.append(value) }
        case "author":
            inAuthor = false
        default:
            break
        }
        text = ""
    }
}

struct DiscoverView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var library: [PaperItem]
    @State private var keyword = "sparse low-rank matrix recovery"
    @State private var results: [ArxivPaper] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var importingID: String?

    private let quickKeywords = [
        "sparse low-rank matrix recovery",
        "compressed sensing",
        "ISTA FISTA sparse recovery",
        "robust matrix completion",
        "projected subgradient method",
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(quickKeywords, id: \.self) { word in
                        Button(word) {
                            keyword = word
                            Task { await load() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            Divider()
            if isLoading {
                Spacer()
                ProgressView("正在拉 arXiv 最新论文…")
                Spacer()
            } else if let errorMessage {
                ContentUnavailableView("拉取失败", systemImage: "wifi.exclamationmark",
                                       description: Text(errorMessage))
            } else if results.isEmpty {
                ContentUnavailableView("最新论文", systemImage: "sparkles",
                                       description: Text("输入关键词或点上面的方向，按提交时间从新到旧列出 arXiv 论文"))
            } else {
                List(results) { paper in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(paper.title).font(.headline)
                        Text("\(paper.authors.joined(separator: ", ")) · \(paper.year > 0 ? String(paper.year) : "") · arXiv:\(paper.arxivID)")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(paper.abstractText)
                            .font(.subheadline).lineLimit(3).foregroundStyle(.secondary)
                        HStack {
                            if library.contains(where: { $0.arxivID == paper.arxivID }) {
                                Label("已在文库", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green).font(.subheadline)
                            } else {
                                Button {
                                    Task { await importPaper(paper) }
                                } label: {
                                    if importingID == paper.arxivID {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Label("入库并下载 PDF", systemImage: "arrow.down.circle")
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(importingID != nil)
                            }
                            if let pdfURL = paper.pdfURL {
                                Link("arXiv 原文", destination: pdfURL).font(.subheadline)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("发现最新论文")
        .searchable(text: $keyword, prompt: "关键词，如 compressed sensing")
        .onSubmit(of: .search) { Task { await load() } }
        .task { if results.isEmpty { await load() } }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            results = try await ArxivService.search(keyword: keyword)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func importPaper(_ paper: ArxivPaper) async {
        importingID = paper.arxivID
        defer { importingID = nil }
        let item = PaperItem(title: paper.title)
        item.authors = paper.authors.joined(separator: ", ")
        item.year = paper.year
        item.abstractText = paper.abstractText
        item.arxivID = paper.arxivID
        item.sourceURL = "https://arxiv.org/abs/\(paper.arxivID)"
        item.tag = keyword
        if let pdfURL = paper.pdfURL {
            do {
                item.fileName = try await PaperStore.downloadPDF(from: pdfURL)
                if let url = item.fileURL {
                    item.pageCount = PaperStore.metadata(for: url, fallbackTitle: paper.title).pages
                }
            } catch {
                errorMessage = "PDF 下载失败：\(error.localizedDescription)（元数据已入库）"
            }
        }
        modelContext.insert(item)
        try? modelContext.save()
    }
}
