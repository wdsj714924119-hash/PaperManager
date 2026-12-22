import SwiftUI
import PDFKit

struct ChatMessage: Identifiable {
    var id = UUID()
    var isUser: Bool
    var text: String
}

struct AIChatView: View {
    let paper: PaperItem
    @Environment(\.dismiss) private var dismiss
    @State private var messages: [ChatMessage] = []
    @State private var input = ""
    @State private var isAsking = false
    @State private var context = ""

    private let quickPrompts = [
        "速览：用中文概括这篇论文的研究问题、方法、主要结论",
        "这篇论文的创新点和局限分别是什么？",
        "把这篇论文的结构列成大纲，每节一句话",
        "解释这篇论文里最核心的公式或定理",
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if messages.isEmpty {
                                Text("基于这篇论文内容回答，点下面的快捷问题或自己输入。")
                                    .foregroundStyle(.secondary)
                                ForEach(quickPrompts, id: \.self) { prompt in
                                    Button(prompt) { Task { await ask(prompt) } }
                                        .buttonStyle(.bordered)
                                }
                            }
                            ForEach(messages) { message in
                                HStack {
                                    if message.isUser { Spacer(minLength: 40) }
                                    Text(message.text)
                                        .textSelection(.enabled)
                                        .padding(10)
                                        .background(message.isUser
                                                    ? Color.accentColor.opacity(0.15)
                                                    : Color.secondary.opacity(0.12))
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                    if !message.isUser { Spacer(minLength: 40) }
                                }
                                .id(message.id)
                            }
                            if isAsking {
                                HStack { ProgressView().controlSize(.small); Text("思考中…").foregroundStyle(.secondary) }
                            }
                        }
                        .padding()
                    }
                    .onChange(of: messages.count) {
                        if let last = messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }
                Divider()
                HStack {
                    TextField("问这篇论文…", text: $input, axis: .vertical)
                        .lineLimit(1...4)
                        .onSubmit { Task { await ask(input) } }
                    Button("发送") { Task { await ask(input) } }
                        .disabled(isAsking || input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(10)
            }
            .navigationTitle("AI 问答")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { loadContext() }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 560)
        #endif
    }

    private func loadContext() {
        guard let url = paper.fileURL, let document = PDFDocument(url: url) else { return }
        context = PaperText.contextText(from: document)
    }

    private func ask(_ question: String) async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isAsking else { return }
        input = ""
        messages.append(ChatMessage(isUser: true, text: trimmed))
        isAsking = true
        defer { isAsking = false }
        let prompt = """
        你是论文阅读助手，只根据下面这篇论文的内容用中文回答，论文里没有的就说论文未提及，不要编造。涉及具体内容时注明页码。
        论文标题：\(paper.title)
        论文内容（可能截断）：
        \(context)
        问题：\(trimmed)
        """
        do {
            let answer = try await AIService.chat(prompt: prompt)
            messages.append(ChatMessage(isUser: false, text: answer))
        } catch {
            messages.append(ChatMessage(isUser: false, text: "出错了：\(error.localizedDescription)"))
        }
    }
}
