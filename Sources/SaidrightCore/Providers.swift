import Foundation

/// Where text processing goes. Each provider has its own credential slot; a credential is
/// only ever sent to its own provider's host.
public enum ProviderKind: String, Codable, CaseIterable, Sendable {
    /// api.groq.com, OpenAI-compatible Chat Completions. The recommended default: the fastest
    /// editor that passed every faithfulness check (eval/results/2026-10-18-editing-speed.md),
    /// with a free tier.
    case groq
    /// api.openai.com, Responses API, strict JSON schema.
    case openAI
    /// Any OpenAI-compatible Chat Completions endpoint (another vendor or a local server).
    case compatible
}

public struct ProviderSettings: Codable, Equatable, Sendable {
    public var kind: ProviderKind = .groq
    public var openAIModel: String = "gpt-6-luna"
    public var groqModel: String = ProviderSettings.recommendedGroqModel
    /// Base URL for a compatible server, e.g. http://localhost:11434/v1
    public var compatibleBaseURL: String = ""
    public var compatibleModel: String = ""
    /// Sends reasoning_effort "none" to compatible servers (Ollama and others honour it);
    /// thinking models otherwise spend the whole token budget before answering.
    public var compatibleNoReasoning: Bool = true
    /// Edits with the model Saidright runs itself (LocalModelCatalog.editing). Takes the place of
    /// `kind`, whose service and key stay saved. Not a ProviderKind, because 1.x reads this file
    /// too and would drop all settings over a kind it does not know.
    public var builtIn: Bool = false
    /// Hard switch: when true, no text provider request may leave the Mac.
    public var localOnly: Bool = false

    public static let groqBaseURL = "https://api.groq.com/openai/v1/"
    public static let recommendedGroqModel = "openai/gpt-oss-120b"

    public init() {}

    public var model: String {
        if builtIn { return LocalModelCatalog.editing.id }
        return switch kind {
        case .groq: groqModel
        case .openAI: openAIModel
        case .compatible: compatibleModel
        }
    }

    /// Cloud services need a key; a server on this Mac may run without one.
    public var requiresCredential: Bool { !builtIn && kind != .compatible }

    /// Groq always answers without long thinking (fast, and gpt-oss then gets "low").
    var sendsNoReasoning: Bool { kind == .groq || compatibleNoReasoning }

    /// Keychain account that holds the credential for the active provider.
    public var credentialAccount: String {
        switch kind {
        case .openAI: "openai"
        // The same slot a Groq key saved as a compatible server used, so it carries over.
        case .groq: "compatible:api.groq.com"
        case .compatible: "compatible:" + (URL(string: compatibleBaseURL)?.host ?? "unknown")
        }
    }

    public var endpointHost: String? {
        if builtIn { return "127.0.0.1" }
        return switch kind {
        case .openAI: "api.openai.com"
        case .groq: "api.groq.com"
        case .compatible: URL(string: compatibleBaseURL)?.host
        }
    }

    /// Short name for sentences such as "The text goes to Groq".
    public var displayName: String {
        if builtIn { return LocalModelCatalog.editing.name }
        return switch kind {
        case .groq: "Groq"
        case .openAI: "OpenAI"
        case .compatible: isOnDevice ? model : endpointHost ?? model
        }
    }

    /// Enough is filled in to send a request (the key is checked separately).
    public var isConfigured: Bool { !model.isEmpty && endpointHost?.isEmpty == false }

    /// A compatible server on this Mac keeps text local.
    public var isOnDevice: Bool {
        if builtIn { return true }
        guard kind == .compatible, let host = endpointHost else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1"
    }
}

public enum ProviderError: Error, Equatable, Sendable {
    case blockedByLocalOnly
    case missingCredential
    case invalidCredential
    case forbidden
    case modelUnavailable(String)
    case insufficientQuota
    case rateLimited
    case network(String)
    case timeout
    case refused(String)
    case truncated
    case emptyResponse
    case invalidResponse
    case server(Int)
    case invalidConfiguration(String)
    case cancelled
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderError.invalidResponse }
        return (data, http)
    }
}

/// Sends one text task to the configured provider. No automatic retries: every retry is a
/// visible user action, so a slow response can never be billed twice silently.
public struct TextProvider: Sendable {
    public var settings: ProviderSettings
    public var credential: String?
    public var transport: HTTPTransport
    public var timeout: TimeInterval = 45

    public init(settings: ProviderSettings, credential: String?, transport: HTTPTransport = URLSessionTransport()) {
        self.settings = settings
        self.credential = credential
        self.transport = transport
    }

    /// The model in the app answers one request after the other, so a second one at the same time
    /// would only make the first wait.
    var answersInParallel: Bool { !settings.builtIn }

    /// Plain-text completion (editor).
    public func complete(system: String, user: String, maxOutputTokens: Int = 2000) async throws -> String {
        try await run(system: system, user: user, schema: nil, maxOutputTokens: maxOutputTokens)
    }

    /// Structured completion that must match `schema`.
    public func completeJSON(system: String, user: String, schemaName: String, schema: [String: Any], maxOutputTokens: Int = 2500) async throws -> String {
        try await run(system: system, user: user, schema: (schemaName, schema), maxOutputTokens: maxOutputTokens)
    }

    /// Lists model ids available to this credential (GET /models). Free of charge.
    public func listModels() async throws -> [String] {
        let request = try makeRequest(path: "models", body: nil)
        let (data, response) = try await send(request)
        try Self.check(response, data: data, model: settings.model)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = object["data"] as? [[String: Any]] else { throw ProviderError.invalidResponse }
        return list.compactMap { $0["id"] as? String }.sorted()
    }

    /// Opens the connection to the provider ahead of the request (DNS, TCP and TLS take about
    /// 0.15–0.2 s when the last request was a while ago). A HEAD without credentials: nothing is
    /// billed or sent. The shared session keeps the connection for the real request.
    public static func warmUp(_ settings: ProviderSettings, session: URLSession = .shared) async {
        if settings.builtIn { return } // the app loads its own model
        if settings.isOnDevice { return await loadLocalModel(settings, session: session) }
        guard !(settings.localOnly && !settings.isOnDevice) else { return }
        let base = switch settings.kind {
        case .openAI: "https://api.openai.com/v1/"
        case .groq: ProviderSettings.groqBaseURL
        case .compatible: settings.compatibleBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let url = URL(string: base), url.scheme == "https" else { return }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "HEAD"
        _ = try? await session.data(for: request)
    }

    /// Ollama unloads a model after a few minutes, and loading it again took 4.8 s of the wait
    /// after a dictation. A request without a prompt only loads the model, so it happens while the
    /// person speaks. Other local servers do not know this address and answer with an error.
    static func loadLocalModel(_ settings: ProviderSettings, session: URLSession) async {
        guard let base = URL(string: settings.compatibleBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)), let url = URL(string: "/api/generate", relativeTo: base) else { return }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["model": settings.model])
        _ = try? await session.data(for: request)
    }

    func run(system: String, user: String, schema: (String, [String: Any])?, maxOutputTokens: Int) async throws -> String {
        let model = settings.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty, !model.contains(where: \.isWhitespace) else { throw ProviderError.invalidConfiguration("model") }
        var schemaFormat: [String: Any]?
        if let (name, schema) = schema { schemaFormat = ["type": "json_schema", "json_schema": ["name": name, "strict": true, "schema": schema]] }
        if settings.builtIn {
            let body = Self.builtInBody(system: system, user: user, maxOutputTokens: maxOutputTokens, format: schemaFormat)
            var request = URLRequest(url: URL(string: "http://127.0.0.1/v1/chat/completions")!, timeoutInterval: timeout) // the app's transport knows the real port
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await send(request)
            try Self.check(response, data: data, model: model)
            return try Self.parseChat(data)
        }
        let body: [String: Any]
        switch settings.kind {
        case .openAI:
            var b: [String: Any] = [
                "model": model,
                "instructions": system,
                "input": user,
                "max_output_tokens": maxOutputTokens,
                "store": false,
            ]
            if Self.supportsNoReasoning(model) { b["reasoning"] = ["effort": "none"] }
            if let (name, schema) = schema {
                b["text"] = ["format": ["type": "json_schema", "name": name, "strict": true, "schema": schema]]
            }
            body = b
        case .compatible, .groq:
            var b: [String: Any] = [
                "model": model,
                "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
                // Thinking models spend part of the budget before answering; without the
                // no-thinking switch the answer would otherwise be cut off (truncated).
                "max_tokens": settings.sendsNoReasoning ? maxOutputTokens : maxOutputTokens + 4000,
                "temperature": 0.2,
            ]
            if settings.sendsNoReasoning { b["reasoning_effort"] = Self.lowestReasoningEffort(model) }
            if let schemaFormat { b["response_format"] = schemaFormat }
            body = b
        }
        let request = try makeRequest(path: settings.kind == .openAI ? "responses" : "chat/completions", body: body)
        let (data, response) = try await send(request)
        try Self.check(response, data: data, model: model)
        return try settings.kind == .openAI ? Self.parseResponses(data) : Self.parseChat(data)
    }

    /// Also used to load the prompt ahead of time: the same beginning is only read once.
    public static func builtInBody(system: String, user: String, maxOutputTokens: Int, format: [String: Any]? = nil) -> [String: Any] {
        var body: [String: Any] = [
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
            "max_tokens": maxOutputTokens, "temperature": 0, "chat_template_kwargs": ["enable_thinking": false],
        ]
        if let format { body["response_format"] = format }
        return body
    }

    func makeRequest(path: String, body: [String: Any]?) throws -> URLRequest {
        if settings.localOnly && !settings.isOnDevice { throw ProviderError.blockedByLocalOnly }
        let base: String
        switch settings.kind {
        case .openAI: base = "https://api.openai.com/v1/"
        case .groq: base = ProviderSettings.groqBaseURL
        case .compatible:
            var b = settings.compatibleBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: b), let scheme = url.scheme, ["http", "https"].contains(scheme), url.host != nil else { throw ProviderError.invalidConfiguration("baseURL") }
            // Plain HTTP is only acceptable for servers on this Mac.
            if scheme == "http" && !settings.isOnDevice { throw ProviderError.invalidConfiguration("insecureURL") }
            if !b.hasSuffix("/") { b += "/" }
            base = b
        }
        guard let url = URL(string: base + path) else { throw ProviderError.invalidConfiguration("baseURL") }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = (credential ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.requiresCredential && key.isEmpty { throw ProviderError.missingCredential }
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        return request
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do { return try await transport.send(request) }
        catch is CancellationError { throw ProviderError.cancelled }
        catch let error as ProviderError { throw error }
        catch let error as URLError {
            switch error.code {
            case .cancelled: throw ProviderError.cancelled
            case .timedOut: throw ProviderError.timeout
            default: throw ProviderError.network(error.code.rawValue.description)
            }
        }
    }

    /// gpt-oss models (e.g. on Groq) reject "none"; "low" is their shortest setting.
    static func lowestReasoningEffort(_ model: String) -> String {
        model.lowercased().contains("gpt-oss") ? "low" : "none"
    }

    static func supportsNoReasoning(_ model: String) -> Bool {
        model.hasPrefix("gpt-6-luna") || model.hasPrefix("gpt-5")
    }

    static func check(_ response: HTTPURLResponse, data: Data, model: String) throws {
        guard response.statusCode != 200 else { return }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let error = object?["error"] as? [String: Any]
        let code = error?["code"] as? String ?? ""
        switch response.statusCode {
        case 401: throw ProviderError.invalidCredential
        case 403: throw ProviderError.forbidden
        case 404: throw ProviderError.modelUnavailable(model)
        case 400 where code == "model_not_found": throw ProviderError.modelUnavailable(model)
        case 429: throw code == "insufficient_quota" ? ProviderError.insufficientQuota : ProviderError.rateLimited
        default: throw ProviderError.server(response.statusCode)
        }
    }

    static func parseResponses(_ data: Data) throws -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ProviderError.invalidResponse }
        if (object["status"] as? String) == "incomplete" { throw ProviderError.truncated }
        var text = ""
        for item in object["output"] as? [[String: Any]] ?? [] where (item["type"] as? String) == "message" {
            for part in item["content"] as? [[String: Any]] ?? [] {
                switch part["type"] as? String {
                case "output_text": text += part["text"] as? String ?? ""
                case "refusal": throw ProviderError.refused(String((part["refusal"] as? String ?? "").prefix(200)))
                default: break
                }
            }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw ProviderError.emptyResponse }
        return trimmed
    }

    static func parseChat(_ data: Data) throws -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let choice = (object["choices"] as? [[String: Any]])?.first else { throw ProviderError.invalidResponse }
        if (choice["finish_reason"] as? String) == "length" { throw ProviderError.truncated }
        let message = choice["message"] as? [String: Any]
        if let refusal = message?["refusal"] as? String, !refusal.isEmpty { throw ProviderError.refused(String(refusal.prefix(200))) }
        let text = (message?["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { throw ProviderError.emptyResponse }
        return text
    }
}
