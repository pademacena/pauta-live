import AVFoundation
import CoreAudio

struct Falha: LocalizedError { let errorDescription: String?; init(_ t: String) { errorDescription = t } }

/// Ouve o som que sai do Mac (Meet, Zoom, Teams, YouTube) sem mudar a saída de áudio.
final class AudioSistema {
    private var tap = AudioObjectID(kAudioObjectUnknown), agregado = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private let fila = DispatchQueue(label: "pauta.audio")
    private var ouvinte: AudioObjectPropertyListenerBlock?
    private var receber: ((AVAudioPCMBuffer) -> Void)?
    private static var saidaPadrao = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    func iniciar(aoFalhar: @escaping (Error) -> Void, _ receber: @escaping (AVAudioPCMBuffer) -> Void) throws {
        self.receber = receber
        try ligar()
        // Trocou de fone no meio da chamada: religa na saída nova.
        let o: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.receber != nil else { return }
            self.desligar()
            do { try self.ligar() } catch { aoFalhar(error) }
        }
        ouvinte = o
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.saidaPadrao, .main, o)
    }

    private func conferir(_ s: OSStatus, _ passo: String) throws { if s != noErr { throw Falha(L("Não consegui ouvir o som do Mac (\(passo), código \(s)).", "Could not capture the Mac audio (\(passo), code \(s)).")) } }

    private func ligar() throws {
        do {
            let d = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
            d.isPrivate = true; d.muteBehavior = .unmuted
            try conferir(AudioHardwareCreateProcessTap(d, &tap), "tap")
            var asbd = AudioStreamBasicDescription(), tam = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            var end = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            try conferir(AudioObjectGetPropertyData(tap, &end, 0, nil, &tam, &asbd), "format")
            guard let formato = AVAudioFormat(streamDescription: &asbd) else { throw Falha(L("Formato de áudio desconhecido.", "Unknown audio format.")) }

            var saida = AudioObjectID(0); tam = 4
            try conferir(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &Self.saidaPadrao, 0, nil, &tam, &saida), "output")
            var uid: Unmanaged<CFString>?; tam = UInt32(MemoryLayout<CFString>.size)
            end.mSelector = kAudioDevicePropertyDeviceUID
            try conferir(AudioObjectGetPropertyData(saida, &end, 0, nil, &tam, &uid), "output")
            let uidSaida = uid!.takeRetainedValue() as String
            let desc: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Pauta", kAudioAggregateDeviceUIDKey: "pauta-" + UUID().uuidString,
                kAudioAggregateDeviceMainSubDeviceKey: uidSaida, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uidSaida]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
            ]
            try conferir(AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agregado), "device")
            let n = formato.isInterleaved ? 1 : Int(formato.channelCount), receber = self.receber
            try conferir(AudioDeviceCreateIOProcIDWithBlock(&proc, agregado, fila) { _, entrada, _, _, _ in
                // Se o fone tiver microfone, os canais dele vêm antes; os da captura são sempre os últimos.
                let l = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: entrada))
                guard l.count >= n, let q = l.last?.mDataByteSize, q > 0,
                      let b = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: q / formato.streamDescription.pointee.mBytesPerFrame) else { return }
                b.frameLength = b.frameCapacity
                let alvo = UnsafeMutableAudioBufferListPointer(b.mutableAudioBufferList)
                for (i, o) in l.suffix(n).enumerated() where o.mData != nil { memcpy(alvo[i].mData!, o.mData!, Int(min(o.mDataByteSize, alvo[i].mDataByteSize))) }
                receber?(b)
            }, "read")
            try conferir(AudioDeviceStart(agregado, proc), "start")
        } catch { desligar(); throw error }
    }

    private func desligar() {
        if let proc { AudioDeviceStop(agregado, proc); AudioDeviceDestroyIOProcID(agregado, proc) }
        proc = nil
        if agregado != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(agregado); agregado = AudioObjectID(kAudioObjectUnknown) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = AudioObjectID(kAudioObjectUnknown) }
    }

    func parar() {
        receber = nil
        if let ouvinte { AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.saidaPadrao, .main, ouvinte) }
        ouvinte = nil; desligar()
    }
}

final class Microfone {
    private let motor = AVAudioEngine()
    func iniciar(_ receber: @escaping (AVAudioPCMBuffer) -> Void) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Falha(L("Sem acesso ao microfone. Libere em Ajustes > Privacidade > Microfone.", "No microphone access. Allow it in System Settings > Privacy & Security > Microphone.")) }
        let f = motor.inputNode.outputFormat(forBus: 0)
        guard f.sampleRate > 0 else { throw Falha(L("Nenhum microfone encontrado.", "No microphone found.")) }
        motor.inputNode.installTap(onBus: 0, bufferSize: 4096, format: f) { b, _ in receber(b) }
        try motor.start()
    }
    func parar() { motor.inputNode.removeTap(onBus: 0); motor.stop() }
}

func pico(_ b: AVAudioPCMBuffer) -> Float {
    guard let c = b.floatChannelData else { return 1 }
    let n = Int(b.frameLength) * (b.format.isInterleaved ? Int(b.format.channelCount) : 1)
    var m: Float = 0
    for i in stride(from: 0, to: n, by: 8) { m = max(m, abs(c[0][i])) }
    return m
}
