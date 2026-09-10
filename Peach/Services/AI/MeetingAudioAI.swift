import Foundation
import AVFoundation
import Speech
import CoreML
import FluidAudio

nonisolated protocol MeetingTranscribing: Sendable {
    func transcribe(_ url: URL, offset: Double) async throws -> [TranscriptSegment]
}
nonisolated protocol MeetingDiarizing: Sendable {
    func diarize(_ url: URL, models: URL) async throws -> [SpeakerInterval]
}
nonisolated struct AppleMeetingTranscriber: MeetingTranscribing {
    @concurrent func transcribe(_ url: URL, offset: Double) async throws -> [TranscriptSegment] {
        guard SpeechTranscriber.isAvailable,
              await SpeechTranscriber.installedLocales.contains(where: { $0.identifier.replacingOccurrences(of: "_", with: "-") == "en-US" }) else {
            throw AIError.message("Finish AI setup to install English speech.")
        }
        let transcriber = SpeechTranscriber(locale: Locale(identifier: "en-US"), transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        return try await withTaskCancellationHandler {
            async let collected: [TranscriptSegment] = collect(transcriber, offset: offset)
            do {
                try await analyzer.start(inputAudioFile: AVAudioFile(forReading: url), finishAfterFile: true)
                let result = try await collected
                try Task.checkCancellation()
                return result
            } catch {
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }
    private func collect(_ transcriber: SpeechTranscriber, offset: Double) async throws -> [TranscriptSegment] {
        var output: [TranscriptSegment] = []
        for try await result in transcriber.results where result.isFinal {
            try Task.checkCancellation()
            for run in result.text.runs {
                guard let time = run.audioTimeRange else { continue }
                let text = String(result.text[run.range].characters)
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                var segment = TranscriptSegment(speaker: "Unknown speaker", timestamp: mockRecordingTime(offset + time.start.seconds), text: text)
                segment.startSeconds = offset + time.start.seconds
                segment.endSeconds = offset + time.end.seconds
                output.append(segment)
            }
        }
        return output
    }
}
nonisolated struct FluidMeetingDiarizer: MeetingDiarizing {
    @concurrent func diarize(_ url: URL, models directory: URL) async throws -> [SpeakerInterval] {
        // Deliberately bypass FluidAudio download/retry helpers. Only local, validated files are loaded.
        func load(_ name: String, cpu: Bool = false) throws -> MLModel {
            let config = MLModelConfiguration(); config.computeUnits = cpu ? .cpuOnly : .all
            return try MLModel(contentsOf: directory.appendingPathComponent(name + ".mlmodelc"), configuration: config)
        }
        let data = try Data(contentsOf: directory.appendingPathComponent("plda-parameters.json"))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let tensors = json?["tensors"] as? [String: Any], let psi = tensors["psi"] as? [String: Any],
              let base64 = psi["data_base64"] as? String, let bytes = Data(base64Encoded: base64), bytes.count % 4 == 0 else {
            throw AIError.message("Speaker model parameters are invalid. Reinstall offline AI.")
        }
        let values: [Double] = stride(from: 0, to: bytes.count, by: 4).map { index in
            let bits = bytes[index..<index+4].enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << ($1.offset * 8) }
            return Double(Float(bitPattern: bits))
        }
        let models = try OfflineDiarizerModels(segmentationModel: load("Segmentation"), fbankModel: load("FBank", cpu: true), embeddingModel: load("Embedding"), pldaRhoModel: load("PldaRho"), pldaPsi: values, compilationDuration: 0)
        try Task.checkCancellation()
        let manager = OfflineDiarizerManager()
        manager.initialize(models: models)
        let result = try await manager.process(url)
        try Task.checkCancellation()
        var names: [String: String] = [:]
        return result.segments.sorted { $0.startTimeSeconds < $1.startTimeSeconds }.map { segment in
            if names[segment.speakerId] == nil { names[segment.speakerId] = "Speaker \(names.count + 1)" }
            return SpeakerInterval(speaker: names[segment.speakerId]!, start: Double(segment.startTimeSeconds), end: Double(segment.endTimeSeconds))
        }
    }
}
nonisolated enum MeetingAudioTimeline {
    @concurrent static func transcriptionChunks(_ url: URL, directory: URL) async throws -> ([URL], [Double]) {
        let input = try AVAudioFile(forReading: url)
        let format = input.processingFormat
        let chunkFrames = AVAudioFramePosition(format.sampleRate * 300)
        var urls: [URL] = []; var offsets: [Double] = []
        var chunkStart: AVAudioFramePosition = 0
        while chunkStart < input.length {
            try Task.checkCancellation()
            let start = max(0, chunkStart - AVAudioFramePosition(format.sampleRate))
            input.framePosition = start
            let destination = directory.appendingPathComponent("speech-\(urls.count).caf")
            let output = try AVAudioFile(forWriting: destination, settings: format.settings)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24_000) else { throw AIError.message("Audio buffer unavailable.") }
            let end = min(input.length, chunkStart + chunkFrames + AVAudioFramePosition(format.sampleRate))
            while input.framePosition < end {
                try Task.checkCancellation()
                try input.read(into: buffer, frameCount: AVAudioFrameCount(min(24_000, end - input.framePosition)))
                try output.write(from: buffer)
            }
            urls.append(destination); offsets.append(Double(start) / format.sampleRate)
            chunkStart += chunkFrames
        }
        return (urls, offsets)
    }

    @concurrent static func join(_ urls: [URL], destination: URL) async throws -> [Double] {
        guard let first = urls.first else { throw AIError.message("This meeting has no recording to process.") }
        let format = try AVAudioFile(forReading: first).processingFormat
        let output = try AVAudioFile(forWriting: destination, settings: format.settings)
        var offsets: [Double] = []; var time = 0.0
        for url in urls {
            let input = try AVAudioFile(forReading: url)
            guard input.processingFormat == format else { throw AIError.message("Recording segments use incompatible audio formats.") }
            offsets.append(time)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24_000) else { throw AIError.message("Audio buffer unavailable.") }
            while input.framePosition < input.length {
                try Task.checkCancellation()
                try input.read(into: buffer)
                try output.write(from: buffer)
            }
            time += Double(input.length) / format.sampleRate
        }
        guard time <= 3600.5 else { throw AIError.message("V1 AI supports recordings up to one hour. This recording remains available for playback.") }
        return offsets
    }
}
