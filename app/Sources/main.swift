import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// Fica por cima de tudo, inclusive de chamada em tela cheia, sem roubar o foco dela.
final class Painel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ f: NSRect, to s: NSScreen?) -> NSRect { f } // deixa a resposta encostar no topo
    init(_ nome: String, _ quadro: NSRect, redimensiona: Bool, fixo: Bool = false, _ v: some View) {
        super.init(contentRect: quadro, styleMask: redimensiona ? [.nonactivatingPanel, .borderless, .resizable] : [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        title = "Pauta: " + nome; level = .statusBar; collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false; backgroundColor = .clear; hasShadow = true; isMovableByWindowBackground = !fixo
        hidesOnDeactivate = false; becomesKeyOnlyIfNeeded = true; isReleasedWhenClosed = false
        let h = Hospedeira(rootView: AnyView(v)); h.sizingOptions = redimensiona ? [.minSize] : []
        contentView = h
        setContentSize(quadro.size)
        if !fixo && !emTeste { setFrameAutosaveName("pauta2-" + nome) }
    }
}
final class Hospedeira: NSHostingView<AnyView> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

@MainActor final class App: NSObject, NSApplicationDelegate {
    let m = Modelo()
    var paineis: [String: Painel] = [:], item: NSStatusItem!, ajustes: NSWindow!, comeco: NSWindow!, novos: AnyCancellable?, idioma: AnyCancellable?, sigilo: AnyCancellable?, escondidos: [Painel] = []
    static var unico: App!

    func applicationDidFinishLaunching(_ n: Notification) {
        Self.unico = self
        let tela = NSScreen.screens.first ?? NSScreen.main!, t = tela.visibleFrame
        let abrir: (String) -> Void = { [weak self] in self?.abrir($0) }
        paineis["sessao"] = Painel("sessao", NSRect(x: t.minX + 24, y: t.maxY - 500, width: 540, height: 480), redimensiona: true, Sessao(m: m, abrir: abrir))
        paineis["bolha"] = Painel("bolha", NSRect(x: t.minX + 24, y: t.minY + 24, width: 52, height: 52), redimensiona: false, Bolha(m: m) { abrir("sessao") })
        let r = Painel("resposta", NSRect(x: tela.frame.midX - 320, y: tela.frame.maxY - 200, width: 640, height: 200), redimensiona: false, fixo: true, Resposta(m: m, entalhe: tela.safeAreaInsets.top, abrir: abrir) { [weak self] s in
            // Cresce para baixo, sempre presa ao topo da tela.
            DispatchQueue.main.async { self?.paineis["resposta"]?.setFrame(NSRect(x: tela.frame.midX - s.width / 2, y: tela.frame.maxY - s.height, width: s.width, height: s.height), display: true) }
        })
        paineis["resposta"] = r
        // Cartão novo abre a resposta sozinho.
        novos = m.$cartoes.map { $0.first?.id }.removeDuplicates().sink { [weak self] id in DispatchQueue.main.async { if id != nil { self?.paineis["resposta"]?.orderFrontRegardless() } else { self?.paineis["resposta"]?.orderOut(nil) } } }

        ajustes = janela(720, 500, Ajustes(m: m) { NSApp.terminate(nil) })
        comeco = janela(600, 520, Comeco(m: m, contas: { abrir("ajustes") }) { [weak self] in self?.m.configurado = true; self?.comeco.close(); abrir("sessao") })
        if m.configurado || emTeste { paineis["sessao"]!.orderFrontRegardless() } else { NSApp.activate(); comeco.makeKeyAndOrderFront(nil) }

        // Teste automático: não aparece na tela nem recebe clique.
        if UserDefaults.standard.string(forKey: "foto") != nil { (Array(paineis.values) as [NSWindow] + [ajustes!, comeco!]).forEach { $0.alphaValue = 0; $0.ignoresMouseEvents = true }; ajustes.orderFrontRegardless(); comeco.orderFrontRegardless() }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "captions.bubble", accessibilityDescription: "Pauta")
        // Menus, dicas e seletores de arquivo são janelas à parte: são marcados assim que surgem.
        sigilo = m.$oculta.sink { [weak self] _ in DispatchQueue.main.async { self?.ocultar() } }
        for n in [NSWindow.didUpdateNotification, NSWindow.didChangeOcclusionStateNotification, NSMenu.didBeginTrackingNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: nil) { [weak self] _ in MainActor.assumeIsolated { self?.ocultar() } }
        }
        // O idioma pode mudar com o app aberto.
        idioma = m.$lingua.sink { [weak self] _ in DispatchQueue.main.async { self?.menus() } }

        atalhos()
        let a = UserDefaults.standard
        if let f = a.string(forKey: "arquivo") { Task { await m.iniciar(arquivo: URL(fileURLWithPath: f), quem: a.string(forKey: "quem") == "voce" ? .voce : .eles, outroCanal: a.bool(forKey: "ambos")) } }
        if let q = a.string(forKey: "pesquisar") { Task { while m.fontes.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }; if a.bool(forKey: "tudo") { m.fontes.forEach { m.ligar($0, true) } }; m.pesquisar(q) } }
        if let l = a.string(forKey: "adicionar") { Task { for c in l.split(separator: ",") { do { try await m.adicionar(String(c), empresa: false); print("ADICIONADO \(m.conta)") } catch { print("RECUSADO \(error.localizedDescription)") } } } }
        if let x = a.string(forKey: "api")?.components(separatedBy: "|"), x.count == 4 { Task { do { try await m.adicionarAPI(x[1], x[0] == "anthropic" ? .anthropic : .compativel, url: x[2], chave: x[3], empresa: false); print("API \(m.conta)") } catch { print("RECUSADA \(error.localizedDescription)") } } }
        if let d = a.string(forKey: "foto") { Task { let e = max(5, a.double(forKey: "espera")); try? await Task.sleep(for: .seconds(e - 12)); if a.string(forKey: "acao") == "explicar" { m.explicar() }; if a.string(forKey: "acao") == "resumir" { m.resumir() }; try? await Task.sleep(for: .seconds(12)); fotografar(d); NSApp.terminate(nil) } }
    }
    private func janela(_ l: Double, _ a: Double, _ v: some View) -> NSWindow {
        let j = NSWindow(contentRect: NSRect(x: 0, y: 0, width: l, height: a), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        j.titleVisibility = .hidden; j.titlebarAppearsTransparent = true; j.isReleasedWhenClosed = false
        j.appearance = NSAppearance(named: .darkAqua); j.contentView = NSHostingView(rootView: v); j.level = .floating; j.center(); return j
    }
    private func ocultar() { let t: NSWindow.SharingType = m.oculta ? .none : .readOnly; for j in NSApp.windows where j.sharingType != t { j.sharingType = t } }
    private func menus() {
        ajustes.title = L("Ajustes da Pauta", "Pauta Settings"); comeco.title = "Pauta"
        let menu = NSMenu()
        menu.addItem(withTitle: L("Mostrar ou esconder tudo (⌃⌥P)", "Show or hide everything (⌃⌥P)"), action: #selector(tudo), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Sair da Pauta", "Quit Pauta"), action: #selector(NSApplication.terminate), keyEquivalent: "")
        item.menu = menu
        // Sem menu Editar, ⌘C e ⌘V não funcionam nos campos.
        let principal = NSMenu(), editar = NSMenuItem(), sub = NSMenu(title: L("Editar", "Edit"))
        for (t, a, k) in [(L("Recortar", "Cut"), "cut:", "x"), (L("Copiar", "Copy"), "copy:", "c"), (L("Colar", "Paste"), "paste:", "v"), (L("Selecionar tudo", "Select All"), "selectAll:", "a")] { sub.addItem(withTitle: t, action: Selector((a)), keyEquivalent: k) }
        editar.submenu = sub; principal.addItem(NSMenuItem()); principal.addItem(editar); NSApp.mainMenu = principal
    }
    func applicationWillTerminate(_ n: Notification) { m.encerrar(); if emTeste { m.comandos.filter(\.api).forEach(Chaves.apagar) } }
    func abrir(_ n: String) {
        switch n {
        case "ajustes": NSApp.activate(); ajustes.makeKeyAndOrderFront(nil)
        case "bolha": paineis["sessao"]?.orderOut(nil); paineis["bolha"]?.orderFrontRegardless()
        case "sessao": paineis["bolha"]?.orderOut(nil); paineis["sessao"]?.orderFrontRegardless()
        case "mostrar": paineis["resposta"]?.orderFrontRegardless()
        default: paineis["resposta"]?.orderOut(nil)
        }
    }
    @objc func tudo() {
        let v = paineis.values.filter(\.isVisible)
        if v.isEmpty { (escondidos.isEmpty ? [paineis["sessao"]!] : escondidos).forEach { $0.orderFrontRegardless() } } else { escondidos = v; v.forEach { $0.orderOut(nil) } }
    }

    func atalhos() {
        var tipo = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in
            var id = EventHotKeyID()
            GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let n = id.id
            DispatchQueue.main.async { MainActor.assumeIsolated { switch n { case 1: App.unico.m.responder(); case 2: App.unico.m.explicar(); default: App.unico.tudo() } } }
            return noErr
        }, 1, &tipo, nil, nil)
        for (i, k) in [kVK_ANSI_R, kVK_ANSI_E, kVK_ANSI_P].enumerated() {
            var r: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(k), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x50415554, id: UInt32(i + 1)), GetApplicationEventTarget(), 0, &r) != noErr { m.aviso = L("Um atalho da Pauta já é usado por outro app.", "Another app already uses one of Pauta's shortcuts.") }
        }
    }

    /// Teste: salva a imagem só das janelas da Pauta, sem capturar a tela.
    func fotografar(_ dir: String) {
        for (n, p) in paineis.map({ ($0.key, $0.value as NSWindow) }) + [("ajustes", ajustes!), ("comeco", comeco!)] { if let v = p.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(n).png")) } }
        for t in m.trechos { print("[\(t.quem.nome)] \(t.texto)\n   -> \(t.traducao)") }
        for c in m.cartoes { print("CARTAO primeiro=\(c.primeiro ?? -1)s total=\(c.total ?? -1)s \(c.titulo)\n\(c.bruto)\(c.erro)") }
        if let r = m.resumo { print("RESUMO pronto=\(r.pronto) \(r.bruto)\(r.erro)") }
        for f in m.fontes { print("FONTE \(f.nome) ligada=\(m.ligada(f)) leitura=\(f.leitura.count) outras=\(f.outras.count) \(f.detalhe)") }
        print("aviso=\(m.aviso) bloqueio=\(m.bloqueio)")
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared, d = App()
    app.setActivationPolicy(.accessory); app.delegate = d
    withExtendedLifetime(d) { app.run() }
}
