import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct PaperRecord: Codable {
    var uuid: UUID
    var title: String
    var authors: String
    var year: Int
    var abstractText: String
    var tag: String
    var notes: String
    var isFavorite: Bool
    var fileName: String?
    var arxivID: String?
    var doi: String?
    var sourceURL: String?
    var pageCount: Int
    var lastPage: Int
    var addedAt: Date
}

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var papers: [PaperItem]
    @State private var provider: AIProvider = AISettings.provider
    @State private var baseURL: String = AISettings.baseURL
    @State private var model: String = AISettings.model
    @State private var apiKey: String = AISettings.apiKey
    @State private var testResult: String?
    @State private var isTesting = false
    @State private var showFolderPicker = false
    @State private var storageName: String = PaperStore.storageDisplayName
    @State private var message: String?

    var body: some View {
        Form {
            Section("AI 翻译") {
                Picker("服务商", selection: $provider) {
                    ForEach(AIProvider.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .onChange(of: provider) {
                    AISettings.provider = provider
                    if provider != .custom {
                        baseURL = provider.defaultBaseURL
                        model = provider.defaultModel
                    }
                    saveAI()
                }
                Text(provider.keyHint).font(.caption).foregroundStyle(.secondary)
                SecureField("API Key（只存在本机钥匙串）", text: $apiKey)
                    .onChange(of: apiKey) { saveAI() }
                TextField("接口地址", text: $baseURL)
                    .onChange(of: baseURL) { saveAI() }
                TextField("模型名", text: $model)
                    .onChange(of: model) { saveAI() }
                HStack {
                    Button {
                        Task { await testAI() }
                    } label: {
                        if isTesting { ProgressView().controlSize(.small) }
                        else { Text("测试翻译") }
                    }
                    .disabled(isTesting)
                    if let testResult {
                        Text(testResult).font(.subheadline).lineLimit(3)
                    }
                }
            }

            Section("论文存储（Google 云盘）") {
                LabeledContent("当前位置", value: storageName)
                Text("Mac：先装 Google Drive 桌面版并登录，在访达的「Google 云盘」里建一个 PaperManager 文件夹，再点下面选择它。之后导入的论文 PDF 就存在云盘里自动同步。iPhone：装 Google Drive App，在「文件」里能看到云盘，同样选那个文件夹。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("选择存储文件夹…") { showFolderPicker = true }
                Button("把已有论文迁移到这个文件夹") {
                    let count = PaperStore.migrateToCurrentDirectory()
                    message = "迁移了 \(count) 个 PDF 到当前存储文件夹"
                }
                Button("恢复 App 本地存储", role: .destructive) {
                    PaperStore.clearCustomDirectory()
                    storageName = PaperStore.storageDisplayName
                }
            }

            Section("文库信息同步") {
                Text("PDF 在云盘里，标题/笔记这些信息存在 library.json 里，也放在同一文件夹。换设备时先选同一云盘文件夹，再点「从云盘导入文库信息」。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("导出文库信息到存储文件夹") { exportLibrary() }
                Button("从存储文件夹导入文库信息") { importLibrary() }
            }
        }
        .navigationTitle("设置")
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                do {
                    try PaperStore.setCustomDirectory(url)
                    storageName = PaperStore.storageDisplayName
                    let count = PaperStore.migrateToCurrentDirectory()
                    message = "已切换到：\(url.path)，并迁移了 \(count) 个已有 PDF"
                } catch {
                    message = "选择文件夹失败：\(error.localizedDescription)"
                }
            case .failure(let error):
                message = error.localizedDescription
            }
        }
        .alert("提示", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func saveAI() {
        AISettings.provider = provider
        AISettings.baseURL = baseURL
        AISettings.model = model
        AISettings.apiKey = apiKey
    }

    private func testAI() async {
        saveAI()
        isTesting = true
        defer { isTesting = false }
        do {
            let result = try await AIService.translate("Sparse recovery via iterative thresholding.")
            testResult = "成功：\(result)"
        } catch {
            testResult = "失败：\(error.localizedDescription)"
        }
    }

    private func exportLibrary() {
        let records = papers.map {
            PaperRecord(uuid: $0.uuid, title: $0.title, authors: $0.authors, year: $0.year,
                        abstractText: $0.abstractText, tag: $0.tag, notes: $0.notes,
                        isFavorite: $0.isFavorite, fileName: $0.fileName, arxivID: $0.arxivID,
                        doi: $0.doi, sourceURL: $0.sourceURL, pageCount: $0.pageCount,
                        lastPage: $0.lastPage, addedAt: $0.addedAt)
        }
        do {
            let data = try JSONEncoder().encode(records)
            try data.write(to: PaperStore.directory.appendingPathComponent("library.json"))
            message = "已导出 \(records.count) 篇的文库信息到存储文件夹"
        } catch {
            message = "导出失败：\(error.localizedDescription)"
        }
    }

    private func importLibrary() {
        let url = PaperStore.directory.appendingPathComponent("library.json")
        do {
            let data = try Data(contentsOf: url)
            let records = try JSONDecoder().decode([PaperRecord].self, from: data)
            var added = 0
            for record in records where !papers.contains(where: { $0.uuid == record.uuid }) {
                let item = PaperItem(title: record.title)
                item.uuid = record.uuid
                item.authors = record.authors
                item.year = record.year
                item.abstractText = record.abstractText
                item.tag = record.tag
                item.notes = record.notes
                item.isFavorite = record.isFavorite
                item.fileName = record.fileName
                item.arxivID = record.arxivID
                item.doi = record.doi
                item.sourceURL = record.sourceURL
                item.pageCount = record.pageCount
                item.lastPage = record.lastPage
                item.addedAt = record.addedAt
                modelContext.insert(item)
                added += 1
            }
            try? modelContext.save()
            message = "导入完成，新增 \(added) 篇（已有的跳过）"
        } catch {
            message = "导入失败：\(error.localizedDescription)。确认存储文件夹里有 library.json"
        }
    }
}
