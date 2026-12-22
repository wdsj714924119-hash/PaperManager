import SwiftUI
import PDFKit
import Translation

extension View {
    /// 划词翻译：Apple 系统翻译浮层（iOS 17.4+ / macOS 14.4+）
    @ViewBuilder
    func paperTranslation(isPresented: Binding<Bool>, text: String) -> some View {
        if #available(iOS 17.4, macOS 14.4, *) {
            self.translationPresentation(isPresented: isPresented, text: text)
        } else {
            self
        }
    }
}

/// PDFKit 阅读器（iOS / Mac 共用逻辑）
struct PDFKitView {
    let fileURL: URL
    let initialPage: Int
    var onSelectionChange: (String) -> Void
    var onPageChange: (Int) -> Void
    var highlightRequest: Int  // 变化时对当前选区加高亮

    final class Coordinator: NSObject {
        var parent: PDFKitView
        weak var pdfView: PDFView?
        var lastHighlightRequest = 0

        init(_ parent: PDFKitView) { self.parent = parent }

        @objc func selectionChanged() {
            let text = pdfView?.currentSelection?.string ?? ""
            parent.onSelectionChange(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        @objc func pageChanged() {
            guard let pdfView, let page = pdfView.currentPage,
                  let index = pdfView.document?.index(for: page) else { return }
            parent.onPageChange(index)
        }

        func applyHighlightIfNeeded() {
            guard parent.highlightRequest != lastHighlightRequest else { return }
            lastHighlightRequest = parent.highlightRequest
            guard let pdfView, let selection = pdfView.currentSelection else { return }
            for line in selection.selectionsByLine() {
                for page in line.pages {
                    let bounds = line.bounds(for: page)
                    let annotation = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
                    annotation.color = .yellow
                    page.addAnnotation(annotation)
                }
            }
            pdfView.document?.write(to: parent.fileURL)
            pdfView.clearSelection()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makePDFView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        loadDocument(into: view)
        context.coordinator.pdfView = view
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.selectionChanged),
            name: .PDFViewSelectionChanged, object: view)
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.pageChanged),
            name: .PDFViewPageChanged, object: view)
        return view
    }

    func loadDocument(into view: PDFView) {
        guard let document = PDFDocument(url: fileURL) else { return }
        view.document = document
        view.autoScales = true
        // 等视图完成布局再跳页，否则 macOS 上可能只剩灰色空白
        DispatchQueue.main.async {
            view.autoScales = true
            if initialPage > 0, initialPage < document.pageCount,
               let page = document.page(at: initialPage) {
                view.go(to: page)
            }
            #if os(macOS)
            view.needsDisplay = true
            #endif
        }
    }

    func updatePDFView(_ view: PDFView, context: Context) {
        context.coordinator.parent = self
        if view.document == nil {
            loadDocument(into: view)
        }
        context.coordinator.applyHighlightIfNeeded()
    }
}

#if os(iOS)
extension PDFKitView: UIViewRepresentable {
    func makeUIView(context: Context) -> PDFView { makePDFView(context: context) }
    func updateUIView(_ view: PDFView, context: Context) { updatePDFView(view, context: context) }
}
#else
extension PDFKitView: NSViewRepresentable {
    func makeNSView(context: Context) -> PDFView { makePDFView(context: context) }
    func updateNSView(_ view: PDFView, context: Context) { updatePDFView(view, context: context) }
}
#endif

/// 阅读页：选中文字后底部出现「翻译 / 高亮」
struct ReaderView: View {
    @Bindable var paper: PaperItem
    @State private var selectedText = ""
    @State private var showTranslation = false
    @State private var highlightRequest = 0
    @State private var currentPage = 0
    @State private var showAITranslation = false
    @State private var showReflow = false
    @State private var showAIChat = false

    var body: some View {
        Group {
            if let url = paper.fileURL, FileManager.default.fileExists(atPath: url.path) {
                PDFKitView(
                    fileURL: url,
                    initialPage: paper.lastPage,
                    onSelectionChange: { selectedText = $0 },
                    onPageChange: { page in
                        currentPage = page
                        paper.lastPage = page
                    },
                    highlightRequest: highlightRequest
                )
                .id(paper.uuid)
            } else {
                ContentUnavailableView("没有 PDF 文件", systemImage: "doc.questionmark",
                                       description: Text("PDF 文件不在存储位置了（\(paper.fileURL?.path ?? "无路径")）。如果刚换过存储文件夹，去设置里点迁移；或重新导入这篇"))
            }
        }
        .navigationTitle(paper.title)
        .toolbar {
            ToolbarItem {
                Text(paper.pageCount > 0 ? "\(currentPage + 1) / \(paper.pageCount)" : "")
                    .foregroundStyle(.secondary)
            }
            ToolbarItem {
                Button { showReflow = true } label: {
                    Label("重排", systemImage: "text.justify.left")
                }
            }
            ToolbarItem {
                Button { showAIChat = true } label: {
                    Label("AI 问答", systemImage: "bubble.left.and.text.bubble.right")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !selectedText.isEmpty {
                HStack(spacing: 12) {
                    Text(selectedText)
                        .lineLimit(2)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        showAITranslation = true
                    } label: {
                        Label("AI 翻译", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        showTranslation = true
                    } label: {
                        Label("系统翻译", systemImage: "character.bubble")
                    }
                    .buttonStyle(.bordered)
                    Button {
                        highlightRequest += 1
                    } label: {
                        Label("高亮", systemImage: "highlighter")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(10)
                .background(.regularMaterial)
            }
        }
        .paperTranslation(isPresented: $showTranslation, text: selectedText)
        .sheet(isPresented: $showAITranslation) {
            AITranslationView(sourceText: selectedText)
        }
        .sheet(isPresented: $showReflow) {
            ReflowView(paper: paper)
        }
        .sheet(isPresented: $showAIChat) {
            AIChatView(paper: paper)
        }
        .onAppear { currentPage = paper.lastPage }
    }
}


struct AITranslationView: View {
    let sourceText: String
    @Environment(\.dismiss) private var dismiss
    @State private var result = ""
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("原文").font(.headline)
                    Text(sourceText).textSelection(.enabled)
                    Divider()
                    Text("AI 译文").font(.headline)
                    if isLoading {
                        HStack { ProgressView(); Text("翻译中…").foregroundStyle(.secondary) }
                    } else if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    } else {
                        Text(result).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("AI 翻译")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .frame(minWidth: 380, minHeight: 420)
        .task {
            do {
                result = try await AIService.translate(sourceText)
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}
