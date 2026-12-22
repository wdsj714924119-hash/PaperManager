import Foundation
import SwiftData
import PDFKit

@Model
final class PaperItem {
    var uuid: UUID = UUID()
    var title: String = ""
    var authors: String = ""
    var year: Int = 0
    var abstractText: String = ""
    var tag: String = ""
    var notes: String = ""
    var isFavorite: Bool = false
    var fileName: String? = nil
    var arxivID: String? = nil
    var doi: String? = nil
    var sourceURL: String? = nil
    var pageCount: Int = 0
    var lastPage: Int = 0
    var addedAt: Date = Date()

    init(title: String) {
        self.title = title
    }

    var fileURL: URL? {
        guard let fileName else { return nil }
        return PaperStore.directory.appendingPathComponent(fileName)
    }

    var subtitle: String {
        var parts: [String] = []
        if !authors.isEmpty { parts.append(authors) }
        if year > 0 { parts.append(String(year)) }
        if !tag.isEmpty { parts.append(tag) }
        if pageCount > 0 { parts.append("\(pageCount) 页") }
        return parts.joined(separator: " · ")
    }
}

enum PaperStore {
    /// 默认文库目录（App 自己的 Documents/Papers）
    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Papers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 用户选的存储文件夹（如 Google 云盘里的文件夹），没选则用默认目录
    static var directory: URL {
        if let custom = customDirectory { return custom }
        return defaultDirectory
    }

    static var customDirectory: URL? {
        guard let data = UserDefaults.standard.data(forKey: "storage.bookmark") else { return nil }
        var stale = false
        #if os(macOS)
        let options: URL.BookmarkResolutionOptions = [.withSecurityScope]
        #else
        let options: URL.BookmarkResolutionOptions = []
        #endif
        guard let url = try? URL(resolvingBookmarkData: data, options: options,
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        _ = url.startAccessingSecurityScopedResource()
        return url
    }

    static var storageDisplayName: String {
        if let custom = customDirectory { return custom.path }
        return "App 本地（未选云盘文件夹）"
    }

    static func setCustomDirectory(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #if os(macOS)
        let options: URL.BookmarkCreationOptions = [.withSecurityScope]
        #else
        let options: URL.BookmarkCreationOptions = []
        #endif
        let data = try url.bookmarkData(options: options, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: "storage.bookmark")
    }

    static func clearCustomDirectory() {
        UserDefaults.standard.removeObject(forKey: "storage.bookmark")
    }

    /// 把默认目录里的 PDF 迁移到当前存储文件夹，返回迁移数量
    static func migrateToCurrentDirectory() -> Int {
        let target = directory
        guard target != defaultDirectory else { return 0 }
        var count = 0
        let files = (try? FileManager.default.contentsOfDirectory(
            at: defaultDirectory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension.lowercased() == "pdf" {
            let dest = target.appendingPathComponent(file.lastPathComponent)
            if !FileManager.default.fileExists(atPath: dest.path) {
                if (try? FileManager.default.copyItem(at: file, to: dest)) != nil { count += 1 }
            }
        }
        return count
    }

    /// 把外部 PDF 拷贝进 App 文库目录，返回文件名
    static func importPDF(from source: URL) throws -> String {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let name = UUID().uuidString + ".pdf"
        try FileManager.default.copyItem(at: source, to: directory.appendingPathComponent(name))
        return name
    }

    /// 下载远程 PDF 进文库目录，返回文件名
    static func downloadPDF(from remote: URL) async throws -> String {
        let (temp, _) = try await URLSession.shared.download(from: remote)
        let name = UUID().uuidString + ".pdf"
        try FileManager.default.moveItem(at: temp, to: directory.appendingPathComponent(name))
        return name
    }

    static func deleteFile(_ fileName: String?) {
        guard let fileName else { return }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(fileName))
    }

    /// 从 PDF 元数据/首页猜标题、作者、页数
    static func metadata(for fileURL: URL, fallbackTitle: String) -> (title: String, authors: String, pages: Int) {
        guard let doc = PDFDocument(url: fileURL) else { return (fallbackTitle, "", 0) }
        let attrs = doc.documentAttributes ?? [:]
        var title = (attrs[PDFDocumentAttribute.titleAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if title.isEmpty || title.lowercased().hasSuffix(".pdf") {
            title = fallbackTitle
        }
        let authors = (attrs[PDFDocumentAttribute.authorAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (title, authors, doc.pageCount)
    }
}
