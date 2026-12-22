import SwiftUI
import SwiftData
import UniformTypeIdentifiers

enum AppSection: String, CaseIterable, Identifiable {
    case library = "文库"
    case discover = "发现"
    case graph = "图谱"
    case settings = "设置"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .library: return "books.vertical"
        case .discover: return "sparkles"
        case .graph: return "point.3.connected.trianglepath.dotted"
        case .settings: return "gearshape"
        }
    }
}

struct ContentView: View {
    @State private var section: AppSection? = .library
    @State private var selectedPaper: PaperItem?

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $section) { item in
                Label(item.rawValue, systemImage: item.icon).tag(item)
            }
            .navigationTitle("PaperManager")
        } content: {
            switch section ?? .library {
            case .library:
                LibraryView(selectedPaper: $selectedPaper)
            case .discover:
                DiscoverView()
            case .graph:
                GraphView()
            case .settings:
                SettingsView()
            }
        } detail: {
            if section == .library, let selectedPaper {
                PaperDetailView(paper: selectedPaper)
            } else if section == .library {
                ContentUnavailableView("选一篇论文", systemImage: "doc.text",
                                       description: Text("从文库点一篇开始阅读；没有论文就点右上角导入 PDF，或去「发现」入库最新论文"))
            } else {
                ContentUnavailableView("PaperManager", systemImage: "books.vertical",
                                       description: Text("文库管理 · PDF 阅读 · 划词翻译 · 最新论文 · 引用图谱"))
            }
        }
    }
}

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PaperItem.addedAt, order: .reverse) private var papers: [PaperItem]
    @Binding var selectedPaper: PaperItem?
    @State private var searchText = ""
    @State private var showImporter = false
    @State private var showFavoritesOnly = false
    @State private var errorMessage: String?

    private var filtered: [PaperItem] {
        papers.filter { paper in
            if showFavoritesOnly && !paper.isFavorite { return false }
            if searchText.isEmpty { return true }
            let haystack = paper.title + paper.authors + paper.tag + paper.abstractText
            return haystack.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        Group {
            if papers.isEmpty {
                ContentUnavailableView("文库是空的", systemImage: "books.vertical",
                                       description: Text("点右上角 + 导入 PDF，或去「发现」把最新论文入库"))
            } else {
                List(filtered, selection: $selectedPaper) { paper in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(paper.title).font(.headline).lineLimit(2)
                            if paper.isFavorite {
                                Image(systemName: "star.fill").foregroundStyle(.yellow)
                            }
                        }
                        if !paper.subtitle.isEmpty {
                            Text(paper.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if paper.lastPage > 0 {
                            Text("读到第 \(paper.lastPage + 1) 页").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tag(paper)
                    .contextMenu {
                        Button(paper.isFavorite ? "取消收藏" : "收藏", systemImage: "star") {
                            paper.isFavorite.toggle()
                        }
                        Button("删除", systemImage: "trash", role: .destructive) { delete(paper) }
                    }
                }
            }
        }
        .navigationTitle("文库（\(papers.count)）")
        .searchable(text: $searchText, prompt: "搜标题 / 作者 / 标签")
        .toolbar {
            ToolbarItem {
                Toggle(isOn: $showFavoritesOnly) {
                    Image(systemName: showFavoritesOnly ? "star.fill" : "star")
                }
            }
            ToolbarItem {
                Button {
                    showImporter = true
                } label: {
                    Label("导入 PDF", systemImage: "plus")
                }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.pdf],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                for url in urls { importPDF(url) }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .alert("出错了", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func importPDF(_ url: URL) {
        do {
            let fileName = try PaperStore.importPDF(from: url)
            let fallback = url.deletingPathExtension().lastPathComponent
            let meta = PaperStore.metadata(
                for: PaperStore.directory.appendingPathComponent(fileName),
                fallbackTitle: fallback)
            let item = PaperItem(title: meta.title)
            item.authors = meta.authors
            item.pageCount = meta.pages
            item.fileName = fileName
            modelContext.insert(item)
            try? modelContext.save()
            selectedPaper = item
        } catch {
            errorMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    private func delete(_ paper: PaperItem) {
        PaperStore.deleteFile(paper.fileName)
        if selectedPaper?.uuid == paper.uuid { selectedPaper = nil }
        modelContext.delete(paper)
        try? modelContext.save()
    }
}

struct PaperDetailView: View {
    @Bindable var paper: PaperItem
    @State private var showInfo = false

    var body: some View {
        ReaderView(paper: paper)
            .toolbar {
                ToolbarItem {
                    Button {
                        paper.isFavorite.toggle()
                    } label: {
                        Image(systemName: paper.isFavorite ? "star.fill" : "star")
                    }
                }
                ToolbarItem {
                    Button {
                        showInfo = true
                    } label: {
                        Label("信息与笔记", systemImage: "info.circle")
                    }
                }
            }
            .sheet(isPresented: $showInfo) {
                PaperInfoView(paper: paper)
            }
    }
}

struct PaperInfoView: View {
    @Bindable var paper: PaperItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("标题", text: $paper.title, axis: .vertical)
                    TextField("作者", text: $paper.authors)
                    HStack {
                        Text("年份")
                        Spacer()
                        TextField("年份", text: Binding(
                            get: { paper.year > 0 ? String(paper.year) : "" },
                            set: { paper.year = Int($0) ?? 0 }
                        ))
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    TextField("标签，如 低秩恢复", text: $paper.tag)
                    TextField("arXiv ID，如 1706.03762", text: Binding(
                        get: { paper.arxivID ?? "" },
                        set: { paper.arxivID = $0.isEmpty ? nil : $0.trimmingCharacters(in: .whitespaces) }
                    ))
                    TextField("DOI", text: Binding(
                        get: { paper.doi ?? "" },
                        set: { paper.doi = $0.isEmpty ? nil : $0.trimmingCharacters(in: .whitespaces) }
                    ))
                }
                if !paper.abstractText.isEmpty {
                    Section("摘要") {
                        Text(paper.abstractText).font(.subheadline)
                    }
                }
                Section("我的笔记") {
                    TextField("读这篇的想法…", text: $paper.notes, axis: .vertical)
                        .lineLimit(4...10)
                }
                Section {
                    LabeledContent("页数", value: paper.pageCount > 0 ? "\(paper.pageCount)" : "未知")
                    LabeledContent("读到", value: "第 \(paper.lastPage + 1) 页")
                    LabeledContent("入库时间", value: paper.addedAt.formatted(date: .abbreviated, time: .shortened))
                }
            }
            .navigationTitle("信息与笔记")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .frame(minWidth: 360, minHeight: 480)
    }
}
