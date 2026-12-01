import Foundation
import RobotKit

/// Raw-HTTP client for the Claude Messages API (there's no official Swift SDK).
///
/// - Sends `anthropic-version: 2026-10-21` (no sampling parameters).
/// - Streams Server-Sent Events and rebuilds the assistant's content blocks exactly,
///   including thinking blocks and their signatures, so they can be sent back unchanged.
/// - Opts into server-side refusal fallbacks on models that support them.
/// - The API key is read from the Keychain by the caller and never logged.
struct ClaudeClient {
    struct APIError: LocalizedError {
        let status: Int
        let type: String
        let message: String
        var errorDescription: String? {
            switch status {
            case 401: return "The Anthropic API key was rejected. Check it in Settings."
            case 429: return "Rate limited by the Claude API. Try again in a moment."
            case 529: return "Claude is overloaded right now. Try again in a moment."
            default: return "Claude API error \(status): \(message)"
            }
        }
    }

    struct Turn {
        /// Raw content blocks (text, thinking, tool_use, fallback...), to append to history unchanged.
        var content: [JSONValue] = []
        var stopReason: String?
        var model: String?
        var inputTokens = 0
        var outputTokens = 0
        /// tool_use ids whose streamed input wasn't valid JSON.
        var invalidToolInputs: Set<String> = []

        var text: String {
            content.filter { $0["type"]?.string == "text" }.compactMap { $0["text"]?.string }.joined()
        }

        var toolUses: [JSONValue] {
            content.filter { $0["type"]?.string == "tool_use" }
        }
    }

    enum Event {
        /// New visible text for the reply so far.
        case text(String)
    }

    static let apiVersion = "2026-10-21"
    static let fallbackBeta = "server-side-fallback-2026-07-01"
    /// Models that accept `fallbacks: "default"`.
    static let fallbackModels: Set<String> = [
        "claude-sonnet-5-5", "claude-opus-5-5", "claude-opus-5", "claude-fable-5-1", "claude-fable-5-2",
    ]

    let apiKey: String
    private let url = URL(string: "https://api.anthropic.com/v1/messages")!

    private func makeRequest(_ body: JSONValue) throws -> URLRequest {
        var body = body
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if let model = body["model"]?.string, Self.fallbackModels.contains(model), case .object(var o) = body {
            // On a policy decline, the API re-runs the request on a fallback model.
            o["fallbacks"] = .string("default")
            body = .object(o)
            req.setValue(Self.fallbackBeta, forHTTPHeaderField: "anthropic-beta")
        }
        req.httpBody = try body.data()
        return req
    }

    /// One non-streaming request.
    func send(_ body: JSONValue) async throws -> Turn {
        let (data, response) = try await URLSession.shared.data(for: try makeRequest(body))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONValue.parse(data)) ?? .null
        guard (200...299).contains(status) else { throw Self.error(status, json) }
        var turn = Turn()
        turn.content = json["content"]?.array ?? []
        turn.stopReason = json["stop_reason"]?.string
        turn.model = json["model"]?.string
        turn.inputTokens = Int(json["usage"]?["input_tokens"]?.number ?? 0)
        turn.outputTokens = Int(json["usage"]?["output_tokens"]?.number ?? 0)
        return turn
    }

    /// One streaming request. Calls `onEvent` with text as it arrives.
    func stream(_ body: JSONValue, onEvent: @escaping @MainActor (Event) -> Void) async throws -> Turn {
        guard case .object(var o) = body else { return Turn() }
        o["stream"] = .bool(true)
        let (bytes, response) = try await URLSession.shared.bytes(for: try makeRequest(.object(o)))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            throw Self.error(status, (try? JSONValue.parse(data)) ?? .null)
        }

        var turn = Turn()
        var blocks: [Int: [String: JSONValue]] = [:]
        var partialJSON: [Int: String] = [:]
        var visibleText = ""

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let event = try? JSONValue.parse(Data(payload.utf8)) else { continue }
            switch event["type"]?.string {
            case "message_start":
                turn.model = event["message"]?["model"]?.string
                turn.inputTokens = Int(event["message"]?["usage"]?["input_tokens"]?.number ?? 0)
            case "content_block_start":
                guard let index = event["index"]?.number.map(Int.init), let block = event["content_block"]?.object else { continue }
                blocks[index] = block
            case "content_block_delta":
                guard let index = event["index"]?.number.map(Int.init), let delta = event["delta"] else { continue }
                var block = blocks[index] ?? [:]
                func append(_ key: String, _ piece: String) {
                    block[key] = .string((block[key]?.string ?? "") + piece)
                }
                switch delta["type"]?.string {
                case "text_delta":
                    let piece = delta["text"]?.string ?? ""
                    append("text", piece)
                    visibleText += piece
                    let snapshot = visibleText
                    await onEvent(.text(snapshot))
                case "thinking_delta":
                    append("thinking", delta["thinking"]?.string ?? "")
                case "signature_delta":
                    block["signature"] = .string(delta["signature"]?.string ?? "")
                case "input_json_delta":
                    partialJSON[index, default: ""] += delta["partial_json"]?.string ?? ""
                default:
                    break
                }
                blocks[index] = block
            case "content_block_stop":
                guard let index = event["index"]?.number.map(Int.init) else { continue }
                if blocks[index]?["type"]?.string == "tool_use" {
                    let raw = partialJSON[index] ?? ""
                    // Tool input streams eagerly and isn't validated by the API: parse defensively.
                    if raw.isEmpty {
                        blocks[index]?["input"] = .object([:])
                    } else if let parsed = try? JSONValue.parse(Data(raw.utf8)), parsed.object != nil {
                        blocks[index]?["input"] = parsed
                    } else {
                        blocks[index]?["input"] = .object([:])
                        if let id = blocks[index]?["id"]?.string { turn.invalidToolInputs.insert(id) }
                    }
                }
            case "message_delta":
                if let reason = event["delta"]?["stop_reason"]?.string { turn.stopReason = reason }
                if let out = event["usage"]?["output_tokens"]?.number { turn.outputTokens = Int(out) }
            case "error":
                throw APIError(status: 0, type: event["error"]?["type"]?.string ?? "error",
                               message: event["error"]?["message"]?.string ?? "stream error")
            default:
                break
            }
        }
        turn.content = blocks.keys.sorted().compactMap { blocks[$0].map(JSONValue.object) }
        return turn
    }

    private static func error(_ status: Int, _ json: JSONValue) -> APIError {
        let type = json["error"]?["type"]?.string ?? "error"
        Log.ai.error("claude request failed: \(status) \(type, privacy: .public)")
        return APIError(status: status, type: type, message: json["error"]?["message"]?.string ?? "")
    }
}

/// Convenience builders for request bodies.
enum ClaudeBody {
    static func text(_ s: String) -> JSONValue { .object(["type": .string("text"), "text": .string(s)]) }

    static func message(_ role: String, _ content: JSONValue) -> JSONValue {
        .object(["role": .string(role), "content": content])
    }

    static func request(model: String, maxTokens: Int, effort: String, system: [String],
                        messages: [JSONValue], tools: [JSONValue]? = nil, format: JSONValue? = nil) -> JSONValue {
        var output: [String: JSONValue] = ["effort": .string(effort)]
        if let format { output["format"] = format }
        var body: [String: JSONValue] = [
            "model": .string(model),
            "max_tokens": .number(Double(maxTokens)),
            "system": .array(system.map(text)),
            "messages": .array(messages),
            "output_config": .object(output),
        ]
        if let tools { body["tools"] = .array(tools) }
        return .object(body)
    }

    /// A strict JSON-schema output format.
    static func jsonSchema(_ schema: JSONValue) -> JSONValue {
        .object(["type": .string("json_schema"), "schema": schema])
    }
}
