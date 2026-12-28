import AVFoundation
import Speech

/// Transcrição ao vivo no próprio Mac. O áudio não sai daqui nem é gravado.
final class Transcritor {
    private var entrada: AsyncStream<AnalyzerInput>.Continuation?
    private var analisador: SpeechAnalyzer?
    private var leitura: Task<Void, Never>?
    private var conversor: AVAudioConverter?
    private var formato: AVAudioFormat?

    func iniciar(idioma: String, baixando: @escaping () -> Void, falhou: @escaping (Error) -> Void, resultado: @escaping (String, Bool) -> Void) async throws {
        guard let local = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: idioma)) else { throw Falha(L("Este Mac não transcreve \(idioma).", "This Mac cannot transcribe \(idioma).")) }
        let t = SpeechTranscriber(locale: local, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        if let pedido = try await AssetInventory.assetInstallationRequest(supporting: [t]) { baixando(); try await pedido.downloadAndInstall() }
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw Falha(L("Formato de voz indisponível.", "Voice format unavailable.")) }
        formato = f
        let a = SpeechAnalyzer(modules: [t]), (fluxo, cont) = AsyncStream<AnalyzerInput>.makeStream()
        analisador = a
        leitura = Task {
            do { for try await r in t.results { resultado(String(r.text.characters).trimmingCharacters(in: .whitespacesAndNewlines), r.isFinal) } }
            catch is CancellationError {} catch { falhou(error) }
        }
        try await a.start(inputSequence: fluxo)
        entrada = cont
    }

    func ouvir(_ b: AVAudioPCMBuffer) {
        guard let formato, let entrada else { return }
        if conversor?.inputFormat != b.format { conversor = AVAudioConverter(from: b.format, to: formato); conversor?.primeMethod = .none }
        guard let conversor, let s = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * formato.sampleRate / b.format.sampleRate) + 32) else { return }
        var usado = false
        conversor.convert(to: s, error: nil) { _, st in
            if usado { st.pointee = .noDataNow; return nil }
            usado = true; st.pointee = .haveData; return b
        }
        if s.frameLength > 0 { entrada.yield(AnalyzerInput(buffer: s)) }
    }

    func parar() async {
        entrada?.finish(); entrada = nil
        try? await analisador?.finalizeAndFinishThroughEndOfInput()
        await leitura?.value
        analisador = nil
    }
}
