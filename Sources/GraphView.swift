import SwiftUI
import SwiftData

// MARK: - Semantic Scholar 引用关系

struct S2Paper: Decodable, Identifiable, Hashable {
    var paperId: String?
    var title: String?
    var year: Int?
    var externalIds: [String: String?]?

    var id: String { paperId ?? title ?? UUID().uuidString }
    var arxivID: String? { externalIds?["ArXiv"] ?? nil }
}

private struct S2ReferenceResponse: Decodable {
    struct Entry: Decodable { var citedPaper: S2Paper }
    var data: [Entry]
}

private struct S2CitationResponse: Decodable {
    struct Entry: Decodable { var citingPaper: S2Paper }
    var data: [Entry]
}

enum SemanticScholarService {
    private static func get<T: Decodable>(_ path: String) async throws -> T {
        let url = URL(string: "https://api.semanticscholar.org/graph/v1/paper/\(path)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// 返回 (它引用的, 引用它的)
    static func relations(arxivID: String) async throws -> (references: [S2Paper], citations: [S2Paper]) {
        let fields = "fields=title,year,externalIds&limit=15"
        async let refs: S2ReferenceResponse = get("arXiv:\(arxivID)/references?\(fields)")
        async let cites: S2CitationResponse = get("arXiv:\(arxivID)/citations?\(fields)")
        return (try await refs.data.map(\.citedPaper), try await cites.data.map(\.citingPaper))
    }
}

// MARK: - 图谱

struct GraphNode: Identifiable {
    var id: String
    var title: String
    var year: Int
    var kind: Kind
    var position: CGPoint  // 0~1 相对坐标
    enum Kind { case center, reference, citation, library }
}

struct GraphEdge: Identifiable {
    var id: String { from + "->" + to }
    var from: String
    var to: String
    var isCitation: Bool  // true: 引用中心；false: 中心引用它
}

struct GraphView: View {
    @Query(sort: \PaperItem.addedAt, order: .reverse) private var library: [PaperItem]
    @State private var centerID: UUID?
    @State private var nodes: [GraphNode] = []
    @State private var edges: [GraphEdge] = []
    @State private var selectedNode: GraphNode?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var scale: CGFloat = 1
    @State private var dragNodeID: String?

    private var centerPaper: PaperItem? {
        library.first(where: { $0.uuid == centerID }) ?? library.first(where: { $0.arxivID != nil })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("中心论文").foregroundStyle(.secondary)
                Picker("中心论文", selection: Binding(
                    get: { centerPaper?.uuid },
                    set: { centerID = $0; Task { await loadGraph() } }
                )) {
                    ForEach(library.filter { $0.arxivID != nil }) { paper in
                        Text(paper.title).lineLimit(1).tag(Optional(paper.uuid))
                    }
                }
                .labelsHidden()
                Spacer()
                if isLoading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            Divider()

            if library.allSatisfy({ $0.arxivID == nil }) {
                ContentUnavailableView("还没有可画图的论文", systemImage: "point.3.connected.trianglepath.dotted",
                                       description: Text("先去「发现」里入库一篇 arXiv 论文，图谱会以它为中心画出引用和被引关系"))
            } else if let errorMessage {
                ContentUnavailableView("关系拉取失败", systemImage: "wifi.exclamationmark",
                                       description: Text(errorMessage))
            } else {
                graphCanvas
                Divider()
                legendAndSelection
            }
        }
        .navigationTitle("关联脑图")
        .task { if nodes.isEmpty { await loadGraph() } }
    }

    private var graphCanvas: some View {
        GeometryReader { geo in
            Canvas { context, size in
                func point(_ node: GraphNode) -> CGPoint {
                    let cx = size.width / 2, cy = size.height / 2
                    return CGPoint(
                        x: cx + (node.position.x - 0.5) * size.width * scale,
                        y: cy + (node.position.y - 0.5) * size.height * scale)
                }
                let byID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
                for edge in edges {
                    guard let a = byID[edge.from], let b = byID[edge.to] else { continue }
                    var path = Path()
                    path.move(to: point(a))
                    path.addLine(to: point(b))
                    context.stroke(path, with: .color(edge.isCitation ? .orange.opacity(0.6) : .blue.opacity(0.6)),
                                   lineWidth: 1.5)
                }
                for node in nodes {
                    let p = point(node)
                    let radius: CGFloat = node.kind == .center ? 16 : 10
                    let color: Color = switch node.kind {
                    case .center: .red
                    case .reference: .blue
                    case .citation: .orange
                    case .library: .green
                    }
                    let rect = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(color.opacity(selectedNode?.id == node.id ? 1 : 0.75)))
                    let label = node.year > 0 ? "\(node.year)" : ""
                    if !label.isEmpty {
                        context.draw(Text(label).font(.caption2),
                                     at: CGPoint(x: p.x, y: p.y + radius + 8))
                    }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let size = geo.size
                        func toRelative(_ pt: CGPoint) -> CGPoint {
                            CGPoint(x: 0.5 + (pt.x - size.width / 2) / (size.width * scale),
                                    y: 0.5 + (pt.y - size.height / 2) / (size.height * scale))
                        }
                        if dragNodeID == nil {
                            let rel = toRelative(value.startLocation)
                            dragNodeID = nodes.min(by: {
                                hypot($0.position.x - rel.x, $0.position.y - rel.y) <
                                hypot($1.position.x - rel.x, $1.position.y - rel.y)
                            })?.id
                        }
                        if let id = dragNodeID, let index = nodes.firstIndex(where: { $0.id == id }) {
                            nodes[index].position = toRelative(value.location)
                            selectedNode = nodes[index]
                        }
                    }
                    .onEnded { _ in dragNodeID = nil }
            )
            .gesture(
                MagnifyGesture()
                    .onChanged { value in scale = min(max(value.magnification, 0.5), 3) }
            )
        }
    }

    private var legendAndSelection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                Label("中心", systemImage: "circle.fill").foregroundStyle(.red)
                Label("它引用的", systemImage: "circle.fill").foregroundStyle(.blue)
                Label("引用它的", systemImage: "circle.fill").foregroundStyle(.orange)
                Label("文库里", systemImage: "circle.fill").foregroundStyle(.green)
            }
            .font(.caption)
            if let selectedNode {
                Text(selectedNode.title).font(.subheadline).lineLimit(2)
            } else {
                Text("拖动节点可移动，双指捏合缩放，点节点看标题")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func loadGraph() async {
        guard let center = centerPaper, let arxivID = center.arxivID else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let relations = try await SemanticScholarService.relations(arxivID: arxivID)
            var newNodes: [GraphNode] = [
                GraphNode(id: "center", title: center.title, year: center.year,
                          kind: .center, position: CGPoint(x: 0.5, y: 0.5))
            ]
            var newEdges: [GraphEdge] = []

            func place(_ papers: [S2Paper], kind: GraphNode.Kind, baseAngle: Double, isCitation: Bool) {
                let list = papers.filter { ($0.title ?? "").isEmpty == false }
                for (index, paper) in list.enumerated() {
                    let fraction = list.count <= 1 ? 0.5 : Double(index) / Double(list.count - 1)
                    let angle = baseAngle + (fraction - 0.5) * 2.4
                    let radius = 0.34
                    let nodeID = paper.id + (isCitation ? "-cite" : "-ref")
                    let inLibrary = paper.arxivID != nil && library.contains(where: { $0.arxivID == paper.arxivID })
                    newNodes.append(GraphNode(
                        id: nodeID, title: paper.title ?? "", year: paper.year ?? 0,
                        kind: inLibrary ? .library : kind,
                        position: CGPoint(x: 0.5 + radius * cos(angle), y: 0.5 + radius * sin(angle))))
                    newEdges.append(isCitation
                        ? GraphEdge(from: nodeID, to: "center", isCitation: true)
                        : GraphEdge(from: "center", to: nodeID, isCitation: false))
                }
            }
            place(relations.references, kind: .reference, baseAngle: .pi, isCitation: false)
            place(relations.citations, kind: .citation, baseAngle: 0, isCitation: true)
            nodes = newNodes
            edges = newEdges
            selectedNode = newNodes.first
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
