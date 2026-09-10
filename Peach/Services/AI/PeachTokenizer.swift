import Foundation
import MLXLMCommon
import Tokenizers
nonisolated struct HuggingFaceTokenizer: MLXLMCommon.Tokenizer {
    private let tokenizer: any Tokenizers.Tokenizer

    init(_ tokenizer: any Tokenizers.Tokenizer) {
        self.tokenizer = tokenizer
    }

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        tokenizer.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        tokenizer.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? {
        tokenizer.convertTokenToId(token)
    }

    func convertIdToToken(_ id: Int) -> String? {
        tokenizer.convertIdToToken(id)
    }

    var bosToken: String? { tokenizer.bosToken }
    var eosToken: String? { tokenizer.eosToken }
    var unknownToken: String? { tokenizer.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        do {
            return try tokenizer.applyChatTemplate(
                messages: messages,
                tools: tools,
                additionalContext: additionalContext
            )
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw MLXLMCommon.TokenizerError.missingChatTemplate
        }
    }
}

nonisolated struct HuggingFaceTokenizerLoader: TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        try await LocalTokenizerCache.shared.load(from: directory)
    }
}

/// Tokenizers contain vocabulary/template data, not model weights or conversation state.
/// Peach installs models in immutable revision directories, so a directory identifies the
/// exact tokenizer. Keep only the most recently used tokenizer; never consult the network.
actor LocalTokenizerCache {
    typealias Load = @Sendable (URL) async throws -> any MLXLMCommon.Tokenizer

    static let shared = LocalTokenizerCache { directory in
        HuggingFaceTokenizer(try await AutoTokenizer.from(modelFolder: directory))
    }

    private let loader: Load
    private var cached: (directory: URL, tokenizer: any MLXLMCommon.Tokenizer)?
    private var generation = 0

    init(loader: @escaping Load) { self.loader = loader }

    nonisolated static func directoryKey(_ directory: URL) -> URL {
        let resolved = directory.standardizedFileURL.resolvingSymlinksInPath()
        // URL equality distinguishes a trailing directory slash. Both spellings refer
        // to the same installation, including when a path was built with an extra '.'.
        return URL(filePath: resolved.path, directoryHint: .isDirectory)
    }

    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        try Task.checkCancellation()
        let key = Self.directoryKey(directory)
        generation += 1
        if let cached, cached.directory == key { return cached.tokenizer }
        let requestGeneration = generation
        let tokenizer = try await loader(key)
        try Task.checkCancellation()
        // An older suspended load must not evict a newer revision's tokenizer.
        if generation == requestGeneration { cached = (key, tokenizer) }
        return tokenizer
    }

    func removeAll() {
        generation += 1
        cached = nil
    }
}
