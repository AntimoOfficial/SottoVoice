import Foundation
import os

struct EmbeddedLLMModel: Identifiable, Hashable {
    let name: String

    var id: String { name }
}

final class EmbeddedLLMService: ObservableObject {
    static let shared = EmbeddedLLMService()
    static let modelName = "Qwen3-0.6B"
    static let modelFileName = "qwen3-0.6b.gguf"
    static let startupTimeout: TimeInterval = 30

    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String?

    private let port = 49321
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "EmbeddedLLMService")
    private var process: Process?
    private var logHandle: FileHandle?
    private var startupTask: Task<Void, Error>?

    var availableModels: [EmbeddedLLMModel] {
        isConfigured ? [EmbeddedLLMModel(name: Self.modelName)] : []
    }

    var isConfigured: Bool {
        FileManager.default.isExecutableFile(atPath: serverURL.path)
            && FileManager.default.fileExists(atPath: modelURL.path)
    }

    var modelURL: URL {
        localLLMDirectory.appendingPathComponent(Self.modelFileName)
    }

    var serverURL: URL {
        if let bundledURL = Bundle.main.url(
            forResource: "llama-server",
            withExtension: nil,
            subdirectory: "LocalLLM"
        ) {
            return bundledURL
        }

        if let overridePath = ProcessInfo.processInfo.environment["SOTTOVOICE_LLAMA_SERVER"],
           !overridePath.isEmpty {
            return URL(fileURLWithPath: overridePath)
        }

        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".dependencies/llama.cpp/build-sottovoice/bin/llama-server")
    }

    @MainActor
    func refreshStatus() async -> Result<[EmbeddedLLMModel], Error> {
        guard isConfigured else {
            isRunning = false
            let error = missingComponentError()
            lastError = error.localizedDescription
            return .failure(error)
        }

        isRunning = await healthCheck()

        lastError = nil
        return .success(availableModels)
    }

    @MainActor
    func prewarm() async throws {
        try await ensureRunning()
    }

    @MainActor
    func enhance(
        text: String,
        systemPrompt: String,
        timeout: TimeInterval
    ) async throws -> String {
        try await ensureRunning()

        var request = URLRequest(url: endpointURL.appendingPathComponent("v1/chat/completions"))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            ChatCompletionRequest(
                model: Self.modelName,
                messages: [
                    .init(role: "system", content: systemPrompt),
                    .init(role: "user", content: text)
                ],
                temperature: 0.1,
                maxTokens: 768,
                stream: false,
                chatTemplateKwargs: .init(enableThinking: false)
            )
        )

        do {
            let (data, response) = try await localSession.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                throw LocalAIError.serverError
            }

            let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
            guard let content = decoded.choices.first?.message.content,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LocalAIError.invalidResponse
            }
            return content
        } catch let error as LocalAIError {
            throw error
        } catch let error as URLError where error.code == .timedOut {
            throw LocalAIError.timeout
        } catch {
            throw LocalAIError.serviceUnavailable
        }
    }

    @MainActor
    func shutdown() {
        startupTask?.cancel()
        startupTask = nil
        stopProcess()
    }

    @MainActor
    private func stopProcess() {
        guard let process else { return }
        if process.isRunning {
            process.terminate()
        }
        self.process = nil
        isRunning = false
        try? logHandle?.close()
        logHandle = nil
    }

    private var localLLMDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.prakashjoshipax.VoiceInk", isDirectory: true)
            .appendingPathComponent("LocalLLM", isDirectory: true)
    }

    private var endpointURL: URL {
        URL(string: "http://127.0.0.1:\(port)")!
    }

    private lazy var localSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    @MainActor
    private func ensureRunning() async throws {
        if await healthCheck() {
            isRunning = true
            lastError = nil
            return
        }

        if let startupTask {
            try await startupTask.value
            return
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { throw LocalAIError.serviceUnavailable }
            try await self.startServer(timeout: Self.startupTimeout)
        }
        startupTask = task

        do {
            try await task.value
            startupTask = nil
        } catch {
            startupTask = nil
            throw error
        }
    }

    @MainActor
    private func startServer(timeout: TimeInterval) async throws {
        stopProcess()
        guard isConfigured else {
            let error = missingComponentError()
            lastError = error.localizedDescription
            throw error
        }

        try FileManager.default.createDirectory(
            at: localLLMDirectory,
            withIntermediateDirectories: true
        )

        let logURL = localLLMDirectory.appendingPathComponent("llama-server.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        let logHandle = try FileHandle(forWritingTo: logURL)
        try logHandle.truncate(atOffset: 0)
        self.logHandle = logHandle

        let process = Process()
        process.executableURL = serverURL
        process.arguments = [
            "--model", modelURL.path,
            "--host", "127.0.0.1",
            "--port", String(port),
            "--ctx-size", "2048",
            "--parallel", "1",
            "--threads", "4",
            "--n-gpu-layers", "99",
            "--jinja",
            "--reasoning-format", "none",
            "--cache-ram", "64",
            "--no-ui"
        ]
        process.standardOutput = logHandle
        process.standardError = logHandle
        process.terminationHandler = { [weak self] terminatedProcess in
            Task { @MainActor [weak self] in
                guard let self, self.process === terminatedProcess else { return }
                self.isRunning = false
                self.logger.error("Local model process exited with status \(terminatedProcess.terminationStatus, privacy: .public)")
            }
        }

        let startedAt = Date()
        logger.notice("Starting local Qwen runtime with a \(timeout, privacy: .public)s readiness budget")
        do {
            try process.run()
            self.process = process
        } catch {
            try? logHandle.close()
            self.logHandle = nil
            throw LocalAIError.serviceUnavailable
        }

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            try Task.checkCancellation()
            if await healthCheck() {
                isRunning = true
                lastError = nil
                logger.notice("Local Qwen runtime ready in \(Date().timeIntervalSince(startedAt), privacy: .public)s")
                return
            }
            if !process.isRunning {
                break
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }

        let didExit = !process.isRunning
        stopProcess()
        let error: LocalAIError = didExit ? .serviceUnavailable : .startupTimedOut
        lastError = error.localizedDescription
        logger.error("Local Qwen runtime failed to become ready: \(error.localizedDescription, privacy: .public)")
        throw error
    }

    @MainActor
    private func healthCheck() async -> Bool {
        var request = URLRequest(url: endpointURL.appendingPathComponent("health"))
        request.timeoutInterval = 0.5
        do {
            let (_, response) = try await localSession.data(for: request)
            guard let response = response as? HTTPURLResponse else { return false }
            return (200...299).contains(response.statusCode)
        } catch {
            return false
        }
    }

    private func missingComponentError() -> LocalAIError {
        if !FileManager.default.isExecutableFile(atPath: serverURL.path) {
            return .runtimeNotFound
        }
        return .modelNotFound
    }
}

enum LocalAIError: Error, LocalizedError {
    case invalidResponse
    case modelNotFound
    case runtimeNotFound
    case serverError
    case serviceUnavailable
    case startupTimedOut
    case timeout

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return String(localized: "Invalid response from the local model")
        case .modelNotFound:
            return String(localized: "The SottoVoice local model is not installed")
        case .runtimeNotFound:
            return String(localized: "The SottoVoice local model runtime is missing")
        case .serverError:
            return String(localized: "The local model returned an error")
        case .serviceUnavailable:
            return String(localized: "The local model is not available")
        case .startupTimedOut:
            return String(localized: "The local model took too long to start")
        case .timeout:
            return String(localized: "The local model request timed out")
        }
    }
}

private struct ChatCompletionRequest: Encodable {
    let model: String
    let messages: [Message]
    let temperature: Double
    let maxTokens: Int
    let stream: Bool
    let chatTemplateKwargs: ChatTemplateKwargs

    enum CodingKeys: String, CodingKey {
        case model, messages, temperature, stream
        case maxTokens = "max_tokens"
        case chatTemplateKwargs = "chat_template_kwargs"
    }

    struct Message: Encodable {
        let role: String
        let content: String
    }

    struct ChatTemplateKwargs: Encodable {
        let enableThinking: Bool

        enum CodingKeys: String, CodingKey {
            case enableThinking = "enable_thinking"
        }
    }
}

private struct ChatCompletionResponse: Decodable {
    let choices: [Choice]

    struct Choice: Decodable {
        let message: Message
    }

    struct Message: Decodable {
        let content: String
    }
}
