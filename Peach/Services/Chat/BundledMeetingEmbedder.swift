import CryptoKit
import Foundation
import Metal
import MLX
import MLXEmbedders
import MLXLMCommon

/// MLXEmbedders owns the encoder implementation; Peach owns the model lifetime.
actor BundledMeetingEmbedder: MeetingEmbedding {
    nonisolated let identity = "minilm-l6:1110a243fdf4706b3f48f1d95db1a4f5529b4d41:mean:256:overlap32:v2"
    private let directory: URL?
    private var container: EmbedderModelContainer?
    private var verified = false
    var isLoaded: Bool { container != nil }

    init(directory: URL? = Bundle.main.url(forResource: "MeetingEmbeddings", withExtension: nil)) {
        self.directory = directory
    }

    func encode(_ text: String) async throws -> [[Float]] {
        try Task.checkCancellation()
        #if targetEnvironment(simulator)
        // The pinned MLX Metal allocator aborts in Device::Device on this simulator.
        // Throw before touching MLX; the caller explicitly reports keyword-only fallback.
        throw AIError.message("Meaning-based search requires a physical device. The simulator uses keyword search.")
        #else
        guard MTLCreateSystemDefaultDevice() != nil else { throw AIError.message("Meaning-based search is unavailable on this device.") }
        guard let directory else { throw AIError.message("The bundled search model is missing. Reinstall Peach to restore it.") }
        if !verified { try verify(directory); verified = true }
        if container == nil {
            Memory.cacheLimit = 32 * 1024 * 1024
            container = try await EmbedderModelFactory.shared.loadContainer(from: directory, using: HuggingFaceTokenizerLoader())
        }
        try Task.checkCancellation()
        return try await container!.perform { context in
            let tokens = context.tokenizer.encode(text: text, addSpecialTokens: false)
            guard !tokens.isEmpty,
                  let cls = context.tokenizer.convertTokenToId("[CLS]"),
                  let sep = context.tokenizer.convertTokenToId("[SEP]") else {
                throw AIError.message("The bundled search tokenizer could not encode this text.")
            }
            var result: [[Float]] = []
            // MiniLM was trained with a 256-wordpiece window. Never silently truncate a passage.
            for start in stride(from: 0, to: tokens.count, by: 222) {
                try Task.checkCancellation()
                let end = min(start + 254, tokens.count)
                let input = MLXArray([cls] + Array(tokens[start..<end]) + [sep]).expandedDimensions(axis: 0)
                let mask = MLXArray.ones(like: input)
                let output = context.model(input, positionIds: nil, tokenTypeIds: MLXArray.zeros(like: input), attentionMask: mask)
                // This older MiniLM config omits a field required by the generic pooling
                // decoder. Select its documented mean pooling explicitly (never CLS fallback).
                let pooled = Pooling(strategy: .mean)(output, mask: mask, normalize: true, applyLayerNorm: false)
                pooled.eval()
                result.append(pooled.asType(.float32).asArray(Float.self))
                if end == tokens.count { break }
            }
            return result
        }
        #endif
    }

    func release() {
        guard container != nil else { return }
        container = nil
        Memory.clearCache()
    }

    private struct Manifest: Decodable {
        struct File: Decodable { var path: String; var bytes: Int; var sha256: String }
        var revision: String
        var files: [File]
    }
    private func verify(_ directory: URL) throws {
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: directory.appendingPathComponent("installation.json")))
        guard manifest.revision == "1110a243fdf4706b3f48f1d95db1a4f5529b4d41" else {
            throw AIError.message("The bundled search model version is incorrect.")
        }
        for file in manifest.files {
            try Task.checkCancellation()
            let url = directory.appendingPathComponent(file.path)
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard data.count == file.bytes, digest == file.sha256 else {
                throw AIError.message("The bundled search model is damaged. Reinstall Peach to restore it.")
            }
        }
    }
}
