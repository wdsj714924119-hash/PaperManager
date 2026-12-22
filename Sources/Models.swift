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
    static var directory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Papers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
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
