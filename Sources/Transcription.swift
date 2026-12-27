import AVFoundation
import Speech

enum DictationError: LocalizedError {
    case unsupportedLanguage, modelMissing, noInput, noFormat
    var errorDescription: String? {
        switch self {
        case .unsupportedLanguage: "Cette langue n'est pas disponible sur ce Mac"
        case .modelMissing: "Langue à installer dans les réglages"
        case .noInput: "Aucun micro détecté"
        case .noFormat: "Format audio non pris en charge"
        }
    }
}

/// Modèles de langue d'Apple, installés par macOS et exécutés sur le Mac.
enum SpeechModels {
    enum Status { case unsupported, missing, downloading, ready }

    static func locale(_ id: String) async -> Locale? {
        guard SpeechTranscriber.isAvailable else { return nil }
        return await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id))
    }
    static func transcriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults],
                          attributeOptions: [])
    }
    static func status(_ id: String) async -> Status {
        guard let locale = await locale(id) else { return .unsupported }
        await reserveIfInstalled(locale)
        switch await AssetInventory.status(forModules: [transcriber(locale)]) {
        case .installed: return .ready
        case .downloading: return .downloading
        case .supported: return .missing
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }
    /// macOS partage les modèles entre applis, mais chaque appli doit réserver sa langue.
    /// Une langue déjà présente devient ainsi utilisable sans téléchargement.
    static func reserveIfInstalled(_ locale: Locale) async {
        guard await SpeechTranscriber.installedLocales.contains(where: { $0.identifier == locale.identifier }) else { return }
        await reserve(locale)
    }
    private static func reserve(_ locale: Locale) async {
        let reserved = await AssetInventory.reservedLocales
        if reserved.contains(where: { $0.identifier == locale.identifier }) { return }
        if reserved.count >= AssetInventory.maximumReservedLocales, let oldest = reserved.first {
            _ = await AssetInventory.release(reservedLocale: oldest)
        }
        _ = try? await AssetInventory.reserve(locale: locale)
    }
    static func install(_ id: String, progress: @escaping @Sendable (Progress) -> Void) async throws {
        guard let locale = await locale(id) else { throw DictationError.unsupportedLanguage }
        await reserve(locale)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber(locale)]) {
            progress(request.progress)
            try await request.downloadAndInstall()
        }
    }
}

/// Transcrit un flux audio. Le son n'est jamais écrit sur le disque ni envoyé.
enum Transcriber {
    static func run(audio: AsyncStream<AVAudioPCMBuffer>, localeID: String, vocabulary: [String],
                    partial: @escaping @Sendable (String) -> Void) async throws -> String {
        guard let locale = await SpeechModels.locale(localeID) else { throw DictationError.unsupportedLanguage }
        await SpeechModels.reserveIfInstalled(locale)
        let module = SpeechModels.transcriber(locale)
        guard await AssetInventory.status(forModules: [module]) == .installed else { throw DictationError.modelMissing }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw DictationError.noFormat
        }
        let analyzer = SpeechAnalyzer(modules: [module], options: .init(priority: .userInitiated, modelRetention: .lingering))
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary
            try await analyzer.setContext(context)
        }
        let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let reader = Task { () throws -> String in
            var final = "", volatile = ""
            for try await result in module.results {
                let piece = String(result.text.characters)
                if result.isFinal { final += piece; volatile = "" } else { volatile = piece }
                partial(final + volatile)
            }
            return final
        }
        do {
            return try await withTaskCancellationHandler {
                try await analyzer.start(inputSequence: inputs)
                let converter = BufferConverter(to: format)
                for await buffer in audio {
                    for output in try converter.convert(buffer) { feed.yield(AnalyzerInput(buffer: output)) }
                }
                for output in try converter.flush() { feed.yield(AnalyzerInput(buffer: output)) }
                feed.finish()
                try Task.checkCancellation()
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                return try await reader.value
            } onCancel: { feed.finish() }
        } catch {
            feed.finish()
            reader.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
}

final class BufferConverter {
    private let target: AVAudioFormat
    private var converter: AVAudioConverter?
    init(to target: AVAudioFormat) { self.target = target }

    func convert(_ buffer: AVAudioPCMBuffer) throws -> [AVAudioPCMBuffer] {
        if buffer.format == target { return [buffer] }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converter?.primeMethod = .none
        }
        return try pull(feeding: buffer)
    }
    /// Récupère les dernières millisecondes gardées par le convertisseur.
    func flush() throws -> [AVAudioPCMBuffer] { converter == nil ? [] : try pull(feeding: nil) }

    private func pull(feeding buffer: AVAudioPCMBuffer?) throws -> [AVAudioPCMBuffer] {
        guard let converter else { throw DictationError.noFormat }
        var pending = buffer, outputs: [AVAudioPCMBuffer] = []
        let ratio = target.sampleRate / converter.inputFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer?.frameLength ?? 4096) * ratio) + 1024
        while true {
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { throw DictationError.noFormat }
            var error: NSError?
            let status = converter.convert(to: out, error: &error) { _, state in
                if let next = pending { pending = nil; state.pointee = .haveData; return next }
                state.pointee = buffer == nil ? .endOfStream : .noDataNow
                return nil
            }
            if let error { throw error }
            if out.frameLength > 0 { outputs.append(out) }
            if status != .haveData || out.frameLength == 0 { return outputs }
        }
    }
}

/// Capture du micro. Un moteur neuf par dictée, pour suivre les changements de micro.
final class Microphone: @unchecked Sendable {
    private let queue = DispatchQueue(label: "micro")
    private var engine: AVAudioEngine?
    private var continuation: AsyncStream<AVAudioPCMBuffer>.Continuation?

    func start(level: @escaping @Sendable (Float) -> Void, failed: @escaping @Sendable (Error) -> Void) -> AsyncStream<AVAudioPCMBuffer> {
        let (stream, continuation) = AsyncStream.makeStream(of: AVAudioPCMBuffer.self)
        queue.async {
            self.tearDown()
            self.continuation = continuation
            let engine = AVAudioEngine()
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                self.tearDown()
                return failed(DictationError.noInput)
            }
            engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
                level(Self.rms(buffer))
                // Le moteur réutilise ses tampons : on garde une copie.
                if let copy = buffer.copy() as? AVAudioPCMBuffer { continuation.yield(copy) }
            }
            do {
                engine.prepare()
                try engine.start()
                self.engine = engine
            } catch {
                engine.inputNode.removeTap(onBus: 0)
                self.tearDown()
                failed(error)
            }
        }
        return stream
    }

    func stop() { queue.async { self.tearDown() } }

    private func tearDown() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        continuation?.finish()
        continuation = nil
    }

    private static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
        return (sum / Float(buffer.frameLength)).squareRoot()
    }
}

enum SpeechModelsList {
    static func identifiers() async -> [String] {
        await SpeechTranscriber.supportedLocales.map(\.identifier).sorted { languageName($0) < languageName($1) }
    }
}
