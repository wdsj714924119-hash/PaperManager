import Foundation
import Security

enum AIProvider: String, CaseIterable, Identifiable {
    case gemini = "Gemini"
    case zhipu = "智谱 GLM"
    case deepseek = "DeepSeek"
    case openai = "OpenAI"
    case custom = "自定义"
    var id: String { rawValue }

    var defaultBaseURL: String {
        switch self {
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
        case .zhipu: return "https://open.bigmodel.cn/api/paas/v4/chat/completions"
        case .deepseek: return "https://api.deepseek.com/chat/completions"
        case .openai: return "https://api.openai.com/v1/chat/completions"
        case .custom: return ""
        }
    }

    var defaultModel: String {
        switch self {
        case .gemini: return "gemini-3.5-flash"
        case .zhipu: return "glm-4-flash"
        case .deepseek: return "deepseek-chat"
        case .openai: return "gpt-4o-mini"
        case .custom: return ""
        }
    }

    var keyHint: String {
        switch self {
        case .gemini: return "在 Google AI Studio 创建 API Key 后粘贴到这里"
        case .zhipu: return "在智谱开放平台 open.bigmodel.cn 的 API Keys 页面创建后粘贴"
        case .deepseek: return "在 DeepSeek 开放平台创建 API Key 后粘贴"
        case .openai: return "在 OpenAI 平台创建 API Key 后粘贴"
        case .custom: return "填你自己的 OpenAI 兼容接口地址、模型名和 Key"
        }
    }
}

enum KeychainStore {
    private static let service = "com.noel.papermanager"
    private static let account = "ai-api-key"

    static func save(_ value: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        if value.isEmpty { return }
        var add = query
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

enum AISettings {
    static var provider: AIProvider {
        get { AIProvider(rawValue: UserDefaults.standard.string(forKey: "ai.provider") ?? "") ?? .gemini }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "ai.provider") }
    }
    static var baseURL: String {
        get { UserDefaults.standard.string(forKey: "ai.baseURL") ?? provider.defaultBaseURL }
        set { UserDefaults.standard.set(newValue, forKey: "ai.baseURL") }
    }
    static var model: String {
        get { UserDefaults.standard.string(forKey: "ai.model") ?? provider.defaultModel }
        set { UserDefaults.standard.set(newValue, forKey: "ai.model") }
    }
    static var apiKey: String {
        get { KeychainStore.load() }
        set { KeychainStore.save(newValue.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
    static var isConfigured: Bool { !apiKey.isEmpty && !baseURL.isEmpty && !model.isEmpty }
}

enum AIService {
    struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { var content: String }
            var message: Message
        }
        var choices: [Choice]
    }

    static func translate(_ text: String) async throws -> String {
        let prompt = """
        你是学术论文翻译助手。把下面这段英文翻译成简体中文，要求：
        1. 术语准确，符合计算数学/优化/压缩感知领域的中文习惯；
        2. 公式、符号、变量名、引用编号保持原样不译；
        3. 只输出译文，不要解释，不要加引号。
        原文：
        \(text)
        """
        return try await chat(prompt: prompt)
    }

    /// 逐段翻译：一次翻多段，用编号分隔返回
    static func translateParagraphs(_ paragraphs: [String]) async throws -> [String] {
        let numbered = paragraphs.enumerated()
            .map { "<<<\($0.offset + 1)>>>\n\($0.element)" }
            .joined(separator: "\n\n")
        let prompt = """
        你是学术论文翻译助手。把下面每一段英文翻译成简体中文，术语准确，公式符号变量名保持原样。
        输出格式严格与输入一致：每段译文前保留 <<<编号>>> 标记，段与段之间空一行，只输出译文，不要解释。
        \(numbered)
        """
        let reply = try await chat(prompt: prompt)
        var results = Array(repeating: "", count: paragraphs.count)
        var currentIndex: Int?
        var buffer: [String] = []
        func flush() {
            if let index = currentIndex, index >= 1, index <= results.count {
                results[index - 1] = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            buffer = []
        }
        for line in reply.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("<<<"), trimmed.hasSuffix(">>>"),
               let number = Int(trimmed.dropFirst(3).dropLast(3)) {
                flush()
                currentIndex = number
            } else {
                buffer.append(line)
            }
        }
        flush()
        // 解析失败的段落单独补翻
        for index in results.indices where results[index].isEmpty {
            results[index] = (try? await translate(paragraphs[index])) ?? "（翻译失败，点翻译本页重试）"
        }
        return results
    }

    static func chat(prompt: String) async throws -> String {
        guard AISettings.isConfigured else {
            throw NSError(domain: "AI", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "还没填 API Key，去左侧「设置」里填"])
        }
        guard let url = URL(string: AISettings.baseURL) else {
            throw NSError(domain: "AI", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "接口地址不对，检查设置里的地址"])
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(AISettings.apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60
        // 503/429 是服务商繁忙，自动重试并换备用模型
        var models = [AISettings.model]
        if AISettings.provider == .gemini {
            for fallback in ["gemini-3.6-flash", "gemini-3.5-flash"] where !models.contains(fallback) {
                models.append(fallback)
            }
        }
        var lastError: Error?
        for (attempt, model) in models.enumerated() {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            let body: [String: Any] = [
                "model": model,
                "messages": [["role": "user", "content": prompt]],
                "temperature": 0.2,
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 200 {
                    let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
                    return decoded.choices.first?.message.content
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                let detail = String(data: data, encoding: .utf8) ?? ""
                lastError = NSError(domain: "AI", code: status,
                    userInfo: [NSLocalizedDescriptionKey: status == 503 || status == 429
                        ? "AI 服务繁忙（\(status)），已自动重试仍失败，过一会儿再试，或在设置里换智谱 GLM"
                        : "AI 接口返回 \(status)：\(String(detail.prefix(300)))"])
                if status != 503 && status != 429 && status != 404 { break }
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NSError(domain: "AI", code: 0,
            userInfo: [NSLocalizedDescriptionKey: "AI 请求失败"])
    }
}
