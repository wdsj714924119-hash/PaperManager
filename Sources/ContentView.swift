import SwiftUI

// 第 1 步：三栏骨架（文库 / 发现 / 图谱），Mac 和 iPhone 共用同一份代码
// 用法：在 Xcode 里把项目自带的 ContentView.swift 全部删掉，粘贴这份内容

struct Paper: Identifiable, Hashable {
    let id = UUID()
    var title: String
    var authors: String
    var year: Int
    var tag: String
}

enum AppSection: String, CaseIterable, Identifiable {
    case library = "文库"
    case discover = "发现"
    case graph = "图谱"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .library: return "books.vertical"
        case .discover: return "sparkles"
        case .graph: return "point.3.connected.trianglepath.dotted"
        }
    }
}

struct ContentView: View {
    @State private var section: AppSection? = .library
    @State private var selectedPaper: Paper?

    // 示例数据，第 2 步会换成 SwiftData 真实文库
    let papers: [Paper] = [
        Paper(title: "Robust Low-Rank Matrix Recovery via Sparse Regularization",
              authors: "示例作者 A, B", year: 2025, tag: "低秩恢复"),
        Paper(title: "ISTA / FISTA for Sparse Recovery: A Comparison",
              authors: "示例作者 C", year: 2024, tag: "压缩感知"),
        Paper(title: "Projected Subgradient Methods Revisited",
              authors: "Xu, Li, Lin", year: 2024, tag: "优化算法"),
    ]

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $section) { item in
                Label(item.rawValue, systemImage: item.icon)
                    .tag(item)
            }
            .navigationTitle("PaperManager")
        } content: {
            switch section ?? .library {
            case .library:
                List(papers, selection: $selectedPaper) { paper in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(paper.title).font(.headline).lineLimit(2)
                        Text("\(paper.authors) · \(String(paper.year)) · \(paper.tag)")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .tag(paper)
                }
                .navigationTitle("文库")
            case .discover:
                ContentUnavailableView("发现最新论文",
                                       systemImage: "sparkles",
                                       description: Text("第 5 步接 arXiv，这里按关键词拉最新论文"))
            case .graph:
                ContentUnavailableView("关联脑图",
                                       systemImage: "point.3.connected.trianglepath.dotted",
                                       description: Text("第 6 步在这里画引用关系图谱"))
            }
        } detail: {
            if let paper = selectedPaper {
                VStack(alignment: .leading, spacing: 12) {
                    Text(paper.title).font(.title2).bold()
                    Text("\(paper.authors) · \(String(paper.year))")
                        .foregroundStyle(.secondary)
                    Text("第 3 步这里换成 PDF 阅读器，第 4 步加划词翻译。")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding()
            } else {
                ContentUnavailableView("选一篇论文",
                                       systemImage: "doc.text",
                                       description: Text("从文库里点一篇，这里打开阅读"))
            }
        }
    }
}

#Preview {
    ContentView()
}
