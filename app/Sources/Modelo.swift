import SwiftUI
import AVFoundation
import Translation

enum Quem { case eles, voce; var nome: String { self == .eles ? L("Eles", "Them") : L("Você", "You") } }
struct Trecho: Identifiable { let id = UUID(); let quem: Quem; var texto: String; var traducao = "" }
struct Cartao: Identifiable {
    let id = UUID(); let titulo: String; var formato = "", passo = "", pesquisa = false; var bruto = "", erro = "", pronto = false
    let inicio = Date(); var primeiro: Double?, total: Double?
    /// Resposta em blocos "MARCA: texto"; funciona também enquanto o texto ainda está chegando.
    func bloco(_ marca: String) -> String {
        guard let a = bruto.range(of: marca + ":") else { return "" }
        let r = bruto[a.upperBound...]
        let fim = ["ENTENDA:", "DIGA:", "TRADUCAO:", "TERMOS:", "RESPOSTA:", "FONTES:", "PESQUISAR:", "RESUMO:", "DECISOES:", "PENDENCIAS:"].compactMap { r.range(of: $0)?.lowerBound }.min() ?? r.endIndex
        return r[..<fim].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
/// Arquivo de notas que a pessoa escolheu para embasar as respostas. É lido de novo a cada uso, não copiado.
struct Nota: Codable, Hashable, Identifiable {
    let caminho: String; var empresa: Bool
    var id: String { caminho }
    var titulo: String { ((caminho as NSString).lastPathComponent as NSString).deletingPathExtension }
}
struct Idioma: Identifiable { let id, pt, en: String; var nome: String { L(pt, en) } }
let idiomas = [Idioma(id: "en-US", pt: "Inglês", en: "English"), Idioma(id: "es-ES", pt: "Espanhol", en: "Spanish"), Idioma(id: "fr-FR", pt: "Francês", en: "French"), Idioma(id: "pt-BR", pt: "Português", en: "Portuguese")]

/// Medidor de áudio, separado do modelo para não redesenhar a conversa dez vezes por segundo.
final class Nivel: ObservableObject {
    @Published var valor: Float = 0
    private var maximo: Float = 0, ultimo = Date.distantPast
    func receber(_ p: Float) { // chamado na fila de áudio
        maximo = max(maximo, p)
        guard Date().timeIntervalSince(ultimo) > 0.09 else { return }
        let v = min(1, sqrt(maximo) * 1.1); maximo = 0; ultimo = Date()
        DispatchQueue.main.async { self.valor = v }
    }
}

@MainActor final class Modelo: ObservableObject {
    @Published var trechos: [Trecho] = []
    @Published var parcial: [Quem: String] = [:]
    @Published var parcialTraduzido = ""
    @Published var cartoes: [Cartao] = [] // o mais novo primeiro
    @Published var indice = 0
    @Published var respostaAberta = true
    @Published var resumo: Cartao?
    @Published var escala = Double(Modelo.salvo("escala", "1")) ?? 1 { didSet { guardar("escala", String(escala)) } }
    @Published var fontes: [Fonte] = []
    @Published var procurandoFontes = false
    @Published var erroFontes = ""
    @Published var ligadas: [String: [String]] = (try? JSONDecoder().decode([String: [String]].self, from: Data(Modelo.salvo("fontesLigadas", "{}").utf8))) ?? [:] { didSet { if let d = try? JSONEncoder().encode(ligadas) { guardar("fontesLigadas", String(decoding: d, as: UTF8.self)) } } }
    @Published var pasta = Modelo.salvo("pasta", "") { didSet { guardar("pasta", pasta) } }
    private var tarefaPesquisa: Task<Void, Never>?, esperas: [Quem: Task<Void, Never>] = [:], ultimaFala: [Quem: String] = [:]
    private var achados: [String] = [], novos: [(quem: Quem, texto: String)] = [], ultimoRespondido = "", quandoRespondeu = Date.distantPast
    @Published var pensando = false
    let nivelEles = Nivel(), nivelVoce = Nivel()
    private var tarefaResumo: Task<Void, Never>?
    @Published var ouvindo = false
    @Published var preparando = false
    @Published var aviso = ""
    @Published var problema = ""
    @Published var modelos: [ModeloIA] = []
    @Published var notas = (try? JSONDecoder().decode([Nota].self, from: Data(Modelo.salvo("notas", "[]").utf8))) ?? [] { didSet { if let d = try? JSONEncoder().encode(notas) { guardar("notas", String(decoding: d, as: UTF8.self)) } } }
    @Published var lingua = Lingua.codigo { didSet { Lingua.pt = lingua == "pt"; guardar("lingua", lingua); prepararTraducao(); Task { await verificarConta() } } }
    @Published var configurado = Modelo.salvo("configurado", Modelo.salvo("tipo", "").isEmpty ? "nao" : "sim") == "sim" { didSet { guardar("configurado", "sim") } }
    @Published var verificando = false
    private var semSom = false
    @Published var configTraducao: TranslationSession.Configuration?
    @Published var faltaTraducao = false
    @Published var idioma = Modelo.salvo("idioma", "en-US") { didSet { guardar("idioma", idioma); prepararTraducao() } }
    @Published var comandos = Modelo.lerComandos() { didSet { if let d = try? JSONEncoder().encode(comandos) { guardar("comandos", String(decoding: d, as: UTF8.self)) } } }
    @Published var nomeConta = Modelo.salvo("conta", "claude") { didSet { guardar("conta", nomeConta); Task { await verificarConta() } } }
    var conta: Comando { comandos.first { $0.nome == nomeConta } ?? comandos[0] }
    static func lerComandos() -> [Comando] {
        let l = (try? JSONDecoder().decode([Comando].self, from: Data(salvo("comandos", "[]").utf8))) ?? []
        return Comando.fixos.map { f in l.first { $0.nome == f.nome } ?? f } + l.filter { !$0.fixo }
    }
    @Published var modelo = Modelo.salvo("modeloIA", "sonnet") { didSet { guardar("modeloIA", modelo); aquecer() } }
    @Published var tipo = Modelo.salvo("tipo", "") { didSet { guardar("tipo", tipo); aquecer() } }
    @Published var automatico = Modelo.salvo("auto", "sim") == "sim" { didSet { guardar("auto", automatico ? "sim" : "nao") } }
    @Published var microfone = Modelo.salvo("mic", "nao") == "sim" { didSet { guardar("mic", microfone ? "sim" : "nao"); if ouvindo { Task { await alternarMicrofone() } } } }
    /// Tira as janelas da Pauta de gravações e de compartilhamento de tela; a pessoa continua vendo.
    @Published var oculta = Modelo.salvo("oculta", "nao") == "sim" { didSet { guardar("oculta", oculta ? "sim" : "nao") } }
    @Published var contexto = Modelo.salvo("nota", "") { didSet { guardar("nota", contexto); aquecer() } }

    private let ia = IA(), sistema = AudioSistema(), mic = Microfone()
    private var vozes: [Quem: Transcritor] = [:]
    private var tradutor: TranslationSession?
    private var tarefa: Task<Void, Never>?
    private var ultimaAuto = Date.distantPast, ultimoSom = Date(), traduzindo = false, micLigado = false
    private var vigia: Timer?

    nonisolated static func salvo(_ k: String, _ p: String) -> String { UserDefaults.standard.string(forKey: k) ?? p }
    private func guardar(_ k: String, _ v: String) { if UserDefaults.standard.string(forKey: "foto") == nil { UserDefaults.standard.set(v, forKey: k) } }
    /// Eles falam a mesma língua de quem usa: não há o que traduzir.
    var mesmaLingua: Bool { idioma.hasPrefix(Lingua.codigo) }
    private var modeloAtual: ModeloIA { modelos.first { $0.id == modelo } ?? ModeloIA(id: modelo, nome: modelo) }
    var nomeIdioma: String { idiomas.first { $0.id == idioma }?.nome ?? idioma }

    init() { prepararTraducao(); Task { await verificarConta() } }

    // MARK: contas e sigilo
    var bloqueio: String {
        if !problema.isEmpty { return problema }
        if tipo.isEmpty { return L("Esta conversa é pessoal ou da empresa? Isso define quais contas podem recebê-la.", "Is this conversation personal or work? That decides which accounts may receive it.") }
        let empresa = tipo == "empresa" || notas.first { $0.id == contexto }?.empresa == true
        return empresa && !conta.empresa ? L("\(conta.nome) não está liberado para conversa da empresa. Legenda e tradução continuam, porque ficam no Mac.", "\(conta.nome) is not allowed to receive work conversations. Captions and translation keep going, because they stay on this Mac.") : ""
    }
    func verificarConta() async {
        let c = conta; verificando = true; problema = L("Verificando \(c.nome)…", "Checking \(c.nome)…")
        async let p = IA.problema(c); async let m = IA.modelos(c)
        let (pp, mm) = await (p, m)
        guard c.nome == conta.nome else { return }
        verificando = false; problema = pp; modelos = mm
        if pp.isEmpty { Task { await atualizarFontes() } }
        if !mm.contains(where: { $0.id == modelo }) { modelo = (["sonnet", "luna", "mini"].lazy.compactMap { k in mm.first { $0.id.contains(k) } }.first ?? mm.first)?.id ?? "" }
        aquecer()
    }
    // MARK: plugins
    func ligada(_ f: Fonte) -> Bool { f.utilizavel && (ligadas[conta.nome].map { $0.contains(f.id) } ?? f.plugin) }
    func ligar(_ f: Fonte, _ v: Bool) {
        var l = Set(ligadas[conta.nome] ?? fontes.filter { $0.plugin }.map(\.id)); if v { l.insert(f.id) } else { l.remove(f.id) }
        ligadas[conta.nome] = l.sorted()
    }
    private var acesso: Acesso? { let l = fontes.filter(ligada); return l.isEmpty || conta.tipo != .claude ? nil : Acesso(ligadas: l, todas: fontes, pasta: pasta) }
    var podePesquisar: Bool { acesso != nil }
    func atualizarFontes() async {
        let c = conta; procurandoFontes = true; erroFontes = ""; fontes = []
        do { let f = try await IA.descobrirFontes(c); if c.nome == conta.nome { fontes = f } } catch { if c.nome == conta.nome { erroFontes = error.localizedDescription } }
        if c.nome == conta.nome { procurandoFontes = false }
    }
    /// Consulta os plugins em paralelo. O que achar passa a valer para as próximas respostas desta conversa.
    func pesquisar(_ tema: String) {
        guard bloqueio.isEmpty else { aviso = bloqueio; return }
        guard let acesso else { aviso = L("Nenhum plugin ligado para \(conta.nome). Veja Ajustes > Plugins.", "No plugin enabled for \(conta.nome). See Settings > Plugins."); return }
        tarefaPesquisa?.cancel()
        let c = Cartao(titulo: tema, passo: L("Abrindo seus plugins", "Opening your plugins"), pesquisa: true); mostrarCartao(c)
        let fluxo = ia.pedir(conta, modeloAtual, L("Tema de busca: ", "Search topic: ") + tema.prefix(2000), acesso: acesso) { p in Task { @MainActor in self.mudar(c.id) { $0.passo = p } } }
        tarefaPesquisa = Task {
            do { for try await t in fluxo { mudar(c.id) { $0.bruto = t } } } catch { mudar(c.id) { $0.erro = error.localizedDescription } }
            mudar(c.id) { $0.pronto = true; $0.total = Date().timeIntervalSince($0.inicio); if Task.isCancelled && $0.bruto.isEmpty { $0.erro = L("Pesquisa interrompida.", "Search interrupted.") } }
            if !Task.isCancelled, let r = cartoes.first(where: { $0.id == c.id })?.bloco("RESPOSTA"), !r.isEmpty { achados.append("\(tema): \(r)"); achados = achados.suffix(6) }
        }
    }
    private func mudar(_ id: UUID, _ f: (inout Cartao) -> Void) { if let i = cartoes.firstIndex(where: { $0.id == id }) { f(&cartoes[i]) } }
    private func mostrarCartao(_ c: Cartao) { cartoes.insert(c, at: 0); indice = 0; respostaAberta = true; if cartoes.count > 30 { cartoes.removeLast() } }

    func adicionar(_ bruto: String, empresa: Bool) async throws {
        let nome = bruto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nome.isEmpty, nome.count <= 500, !nome.contains("\n") else { throw Falha(L("Escreva o comando em uma linha.", "Write the command on a single line.")) }
        guard !comandos.contains(where: { $0.nome == nome }) else { throw Falha(L("“\(nome)” já está na lista.", "“\(nome)” is already on the list.")) }
        let tipo = try await IA.descobrir(nome)
        guard !comandos.contains(where: { $0.nome == nome }) else { return }
        comandos.append(Comando(nome: nome, tipo: tipo, empresa: empresa)); nomeConta = nome
    }
    /// Só entra na lista se o serviço responder com os modelos dele. A chave vai para as Chaves do macOS.
    func adicionarAPI(_ nome: String, _ tipo: Comando.Tipo, url: String, chave: String, empresa: Bool) async throws {
        let chave = chave.trimmingCharacters(in: .whitespacesAndNewlines), nome = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = try API.endereco(url, comChave: !chave.isEmpty)
        let c = Comando(nome: nome.isEmpty ? URL(string: u)?.host() ?? u : nome, tipo: tipo, empresa: empresa, url: u)
        guard !comandos.contains(where: { $0.nome == c.nome }) else { throw Falha(L("“\(c.nome)” já está na lista.", "“\(c.nome)” is already on the list.")) }
        try Chaves.guardar(c, chave)
        do { if try await API.modelos(c).isEmpty { throw Falha(L("\(c.nome) respondeu, mas não tem nenhum modelo. No Ollama, baixe um com: ollama pull <modelo>", "\(c.nome) answered, but has no models. With Ollama, get one with: ollama pull <model>")) } }
        catch { Chaves.apagar(c); throw error }
        guard !comandos.contains(where: { $0.nome == c.nome }) else { return }
        comandos.append(c); nomeConta = c.nome
    }
    func adicionarNotas(_ l: [URL]) { for u in l where !notas.contains(where: { $0.caminho == u.path }) { notas.append(Nota(caminho: u.path, empresa: tipo != "pessoal")) }; if let u = l.first { contexto = u.path } }
    func removerNota(_ n: Nota) { notas.removeAll { $0.id == n.id }; if contexto == n.id { contexto = "" } }

    func remover(_ c: Comando) { guard !c.fixo else { return }; if c.api { Chaves.apagar(c) }; let era = nomeConta == c.nome; comandos.removeAll { $0.nome == c.nome }; if era { nomeConta = "claude" } }
    func liberar(_ c: Comando, _ v: Bool) { if let i = comandos.firstIndex(where: { $0.nome == c.nome }) { comandos[i].empresa = v; aquecer() } }
    private func aquecer() { if ouvindo && bloqueio.isEmpty { ia.aquecer(conta, modelo) } else { ia.esfriar() } }

    // MARK: ouvir
    func alternar() { Task { ouvindo ? await parar() : await iniciar() } }

    func iniciar(arquivo: URL? = nil, quem: Quem = .eles, outroCanal: Bool = false) async {
        guard !preparando, !ouvindo else { return }
        preparando = true; aviso = ""; defer { preparando = false }
        if tradutor == nil { prepararTraducao() }
        do {
            let v = try await abrirVoz(quem), nivel = nivelEles
            if let arquivo { tocarTeste(arquivo, v); if outroCanal { Self.ruido(try await abrirVoz(quem == .eles ? .voce : .eles)) } } else {
                try sistema.iniciar(aoFalhar: { e in Task { @MainActor in self.aviso = e.localizedDescription } }) { [weak self] b in
                    v.ouvir(b); let p = pico(b); nivel.receber(p)
                    if p > 0.0005 { DispatchQueue.main.async { self?.ultimoSom = Date(); if self?.semSom == true { self?.semSom = false; self?.aviso = "" } } }
                }
            }
            ouvindo = true; ultimoSom = Date(); aviso = ""; aquecer()
            if microfone && arquivo == nil { await alternarMicrofone() }
            // Permissão negada não dá erro no macOS: chega só silêncio.
            if arquivo == nil { vigia = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in Task { @MainActor in
                if self.ouvindo, self.aviso.isEmpty, Date().timeIntervalSince(self.ultimoSom) > 15 { self.semSom = true; self.aviso = L("Sem som chegando. Se alguém está falando, libere a Pauta em Ajustes > Privacidade e Segurança > Gravação de Tela e Áudio do Sistema.", "No sound coming in. If someone is talking, allow Pauta in System Settings > Privacy & Security > Screen & System Audio Recording.") }
            } } }
        } catch { aviso = error.localizedDescription; sistema.parar(); await vozes.removeValue(forKey: .eles)?.parar() }
    }

    private func abrirVoz(_ q: Quem) async throws -> Transcritor {
        let v = Transcritor()
        try await v.iniciar(idioma: idioma, baixando: { Task { @MainActor in self.aviso = L("Baixando o reconhecimento de voz em \(self.nomeIdioma). Só na primeira vez.", "Downloading speech recognition for \(self.nomeIdioma). First time only.") } },
                            falhou: { e in Task { @MainActor in self.aviso = L("A transcrição parou: \(e.localizedDescription)", "Transcription stopped: \(e.localizedDescription)") } }) { t, final in Task { @MainActor in self.chegou(q, t, final) } }
        vozes[q] = v; return v
    }

    private func alternarMicrofone() async {
        if microfone, !micLigado {
            do { let v = try await abrirVoz(.voce), nivel = nivelVoce; try await mic.iniciar { v.ouvir($0); nivel.receber(pico($0)) }; micLigado = true }
            catch { aviso = error.localizedDescription; await vozes.removeValue(forKey: .voce)?.parar(); microfone = false }
        } else if !microfone, micLigado { micLigado = false; mic.parar(); await vozes.removeValue(forKey: .voce)?.parar(); parcial[.voce] = nil }
    }

    func parar() async {
        vigia?.invalidate(); sistema.parar(); if micLigado { mic.parar(); micLigado = false }
        ouvindo = false; ia.esfriar()
        for v in vozes.values { await v.parar() }
        vozes = [:]; parcial = [:]; parcialTraduzido = ""; aviso = ""; nivelEles.valor = 0; nivelVoce.valor = 0
    }
    func limpar() { tarefa?.cancel(); tarefa = nil; pensando = false; ultimaFala = [:]; tarefaResumo?.cancel(); resumo = nil; trechos = []; cartoes = []; indice = 0; achados = []; novos = []; ultimoRespondido = ""; tarefaPesquisa?.cancel(); parcial = [:]; parcialTraduzido = "" }

    private func chegou(_ q: Quem, _ t: String, _ final: Bool) {
        guard final else { parcial[q] = t; if q == .eles { traduzirParcial() }; agendar(q); return }
        parcial[q] = nil; if q == .eles { parcialTraduzido = "" }
        guard !t.isEmpty else { return }
        let n = Trecho(quem: q, texto: t); trechos.append(n)
        if trechos.count > 400 { trechos.removeFirst(100) }
        novos.append((q, t)); novos = novos.suffix(12); agendar(q)
        if q == .eles, !mesmaLingua { Task { if let r = try? await tradutor?.translate(t).targetText, let i = trechos.firstIndex(where: { $0.id == n.id }) { trechos[i].traducao = r } } }
    }

    // MARK: tradução no Mac
    private func prepararTraducao() {
        tradutor = nil; configTraducao = nil; faltaTraducao = false
        guard !mesmaLingua else { return }
        let origem = Locale.Language(identifier: String(idioma.prefix(2))), alvo = Locale.Language(identifier: Lingua.alvo), id = idioma, lingua = Lingua.codigo
        Task {
            switch await LanguageAvailability().status(from: origem, to: alvo) {
            case .installed: if id == idioma, lingua == Lingua.codigo { tradutor = TranslationSession(installedSource: origem, target: alvo); traduzirAtrasados() }
            case .supported: if id == idioma, lingua == Lingua.codigo { faltaTraducao = true }
            default: aviso = L("O macOS não traduz de \(nomeIdioma) para português.", "macOS cannot translate from \(nomeIdioma) to English.")
            }
        }
    }
    /// O macOS mostra a própria janela pedindo confirmação do download.
    func pedirTraducao() {
        configTraducao = nil
        DispatchQueue.main.async { self.configTraducao = .init(source: .init(identifier: String(self.idioma.prefix(2))), target: .init(identifier: Lingua.alvo)) }
    }
    private func traduzirAtrasados() {
        guard let tradutor else { return }
        Task { for t in trechos where t.quem == .eles && t.traducao.isEmpty { if let r = try? await tradutor.translate(t.texto).targetText, let i = trechos.firstIndex(where: { $0.id == t.id }) { trechos[i].traducao = r } } }
    }
    func baixarTraducao(_ s: TranslationSession) async {
        do { try await s.prepareTranslation(); prepararTraducao() } catch { aviso = L("A tradução precisa do idioma baixado. Ajustes > Geral > Idioma e Região > Idiomas de Tradução.", "Translation needs the language downloaded. System Settings > General > Language & Region > Translation Languages.") }
    }
    private func traduzirParcial() {
        guard !mesmaLingua, !traduzindo, let tradutor, let t = parcial[.eles], t.count > 8 else { return }
        traduzindo = true
        Task {
            let r = try? await tradutor.translate(t).targetText
            if parcial[.eles] != nil, let r { parcialTraduzido = r }
            try? await Task.sleep(for: .milliseconds(500)); traduzindo = false
            if let a = parcial[.eles], a != t { traduzirParcial() }
        }
    }

    // MARK: ajuda
    private func dados(_ extra: [String: String] = [:], limite: Int = 4000) -> String {
        var d = extra, conversa = trechos.map { "\($0.quem.nome): \($0.texto)" }
        for q in [Quem.eles, .voce] { if let p = parcial[q], !p.isEmpty { conversa.append("\(q.nome): \(p)") } }
        d["conversa"] = String(conversa.joined(separator: "\n").suffix(limite))
        if !achados.isEmpty { d["ja_pesquisado_nos_plugins"] = achados.joined(separator: "\n") }
        if let n = notas.first(where: { $0.id == contexto }) {
            if let t = try? String(contentsOfFile: n.caminho, encoding: .utf8) { d["contexto_de_quem_usa"] = "\(n.titulo)\n\n\(t.prefix(40_000))" } else { aviso = L("Não consegui ler a nota “\(n.titulo)”.", "Could not read the note “\(n.titulo)”.") }
        }
        let j = (try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return "<dados>\n" + String(decoding: j, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c") + "\n</dados>\n" + L("\"Eles\" são os outros; \"Você\" é quem eu ajudo.", "\"Them\" are the other people; \"You\" is the person being helped.") + "\n"
    }
    private var temFala: Bool { !trechos.isEmpty || !(parcial[.eles] ?? "").isEmpty }

    /// Pergunta direta, com ou sem "?", nos idiomas que a Pauta ouve.
    nonisolated static func parecePergunta(_ t: String) -> Bool {
        if t.contains("?") { return true }
        let n = " " + normal(t).split(separator: " ").suffix(30).joined(separator: " ") + " "
        return [" como que ", " como funciona", " como e que ", " como voce ", " como a gente ", " como eu ", " o que e ", " o que significa", " o que voce", " qual ", " quais ", " quanto custa", " quantos ", " quando ", " por que ", " quem e ", " onde ", " voce pode ", " voce consegue ", " voces podem ", " me explica", " explica ", " me fala ", " fala sobre ", " me conta ", " queria saber", " quero saber", " qual seria ",
                " what ", " how ", " why ", " when ", " where ", " which ", " who ", " could you ", " can you ", " would you ", " do you ", " tell me ", " tell us ", " walk us ", " walk me ", " explain ",
                " que es ", " cual ", " cuando ", " por que ", " puedes ", " podrias ", " cuentame ", " qu est ce ", " comment ", " pourquoi ", " pouvez vous "].contains { n.contains($0) }
    }
    nonisolated private static func normal(_ t: String) -> String { t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }

    /// Diário do automático para achar falhas. Só etapas e contagens, nunca o que foi dito.
    nonisolated static func diario(_ t: String) {
        let u = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/Pauta.log"), l = Data("\(Date().formatted(.iso8601)) \(t)\n".utf8)
        if emTeste { print("DIARIO \(t)"); return }
        if let h = try? FileHandle(forWritingTo: u) { if (try? h.seekToEnd()) ?? 0 > 500_000 { try? h.truncate(atOffset: 0) }; try? h.write(contentsOf: l); try? h.close() } else { try? l.write(to: u) }
    }
    private func falaNova(_ q: Quem) -> String { (novos.filter { $0.quem == q }.map(\.texto) + [parcial[q] ?? ""]).joined(separator: " ").trimmingCharacters(in: .whitespaces) }

    /// Espera uma pausa na fala e decide sozinha se vale ajudar. Cada lado da conversa tem a própria espera.
    private func agendar(_ q: Quem) {
        guard automatico, ouvindo else { return }
        let agora = Self.normal(falaNova(q)), parado = (parcial[q] ?? "").isEmpty
        // O reconhecimento repete o mesmo texto; só fala nova reinicia a contagem.
        guard !agora.isEmpty, agora != ultimaFala[q] else { return }
        ultimaFala[q] = agora
        let pergunta = Self.parecePergunta(falaNova(q))
        esperas[q]?.cancel()
        esperas[q] = Task {
            try? await Task.sleep(for: .seconds(!pergunta ? 2.0 : parado ? 0.4 : 1.4))
            while tarefa != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            let t = falaNova(q), palavras = Self.normal(t).split(separator: " "), etapa = "\(q == .eles ? "eles" : "voce") palavras=\(palavras.count) pergunta=\(pergunta)"
            guard ouvindo, automatico, bloqueio.isEmpty else { return Self.diario("\(etapa) parou: ouvindo=\(ouvindo) auto=\(automatico) bloqueado=\(!bloqueio.isEmpty)") }
            // A versão final da fala que acabou de ser respondida não gera outra resposta; repetir a pergunta depois, sim.
            if Date().timeIntervalSince(quandoRespondeu) < 6 {
                let antes = Set(ultimoRespondido.split(separator: " "))
                if palavras.filter({ !antes.contains($0) }).count <= 2 { novos.removeAll { $0.quem == q }; return Self.diario("\(etapa) ignorou: mesma fala") }
            }
            guard palavras.count >= (pergunta ? 2 : 5), pergunta || Date().timeIntervalSince(ultimaAuto) > 8 else { return Self.diario("\(etapa) ignorou: curta ou cedo demais") }
            Self.diario("\(etapa) pediu resposta")
            ultimaAuto = Date(); quandoRespondeu = Date(); ultimoRespondido = palavras.joined(separator: " "); novos = []; ultimaFala = [:]
            responder(sozinha: true, quem: q, gatilho: t)
        }
    }

    func responder() {
        guard temFala || !(parcial[.voce] ?? "").isEmpty else { aviso = L("Ainda não ouvi nada para responder.", "Nothing heard yet to answer."); return }
        esperas.values.forEach { $0.cancel() }; novos = []; ultimaFala = [:]
        let q: Quem = trechos.contains { $0.quem == .eles } || !(parcial[.eles] ?? "").isEmpty ? .eles : .voce
        responder(sozinha: false, quem: q, gatilho: trechos.last { $0.quem == q && Self.parecePergunta($0.texto) }?.texto ?? trechos.last { $0.quem == q }?.texto ?? L("O que responder", "What to answer"))
    }
    private func responder(sozinha: Bool, quem: Quem, gatilho: String) {
        var f = quem == .voce ? L("""
        Quem você ajuda disse isto em voz alta e quer a informação para si: responda a ela, em português do Brasil. Formato:
        RESPOSTA: até 4 frases diretas.
        """, """
        The person you help said this out loud and wants the information for themselves: answer it, in English. Format, keeping the label:
        RESPOSTA: up to 4 direct sentences.
        """) : mesmaLingua ? L("""
        Responda exatamente neste formato, uma marca por linha:
        DIGA: o que eu posso falar agora, em português natural, 1 a 3 frases.
        ENTENDA: em até 15 palavras, o que eles querem saber.
        """, """
        Answer exactly in this format, one label per line, keeping the labels in capital letters:
        DIGA: what I can say right now, in natural English, 1 to 3 sentences.
        ENTENDA: in up to 15 words, what they want to know.
        """) : L("""
        Responda exatamente neste formato, uma marca por linha:
        DIGA: o que eu posso falar agora, em \(nomeIdioma.lowercased()), 1 a 3 frases curtas, com palavras simples e fáceis de pronunciar.
        TRADUCAO: a tradução fiel de DIGA em português do Brasil.
        ENTENDA: em português, em até 15 palavras, o que eles querem saber.
        """, """
        Answer exactly in this format, one label per line, keeping the labels in capital letters:
        DIGA: what I can say right now, in \(nomeIdioma), 1 to 3 short sentences, with simple words that are easy to pronounce.
        TRADUCAO: the faithful English translation of DIGA.
        ENTENDA: in English, in up to 15 words, what they want to know.
        """)
        if podePesquisar { f += L("\nSe a resposta depender de informação sobre projetos, documentos, agenda ou sistemas da pessoa que não está em <dados>, acrescente uma última linha:\nPESQUISAR: o que procurar, em até 15 palavras. Nesse caso, diga acima só o que já dá para afirmar. Não use para conhecimento geral.", "\nIf the answer depends on information about the person's projects, documents, calendar or systems that is not in <dados>, add one last line:\nPESQUISAR: what to look for, in up to 15 words. In that case, only state above what can already be claimed. Do not use it for general knowledge.") }
        if sozinha { f += L("\nVocê foi chamado automaticamente por causa desta fala: \(Self.citar(gatilho))\nAjude se houver pergunta, pedido, dúvida, problema ou assunto em que uma informação ou sugestão seja útil, mesmo sem ponto de interrogação. Só se for cumprimento, conversa solta ou frase sem sentido, responda somente: NADA", "\nYou were called automatically because of this line: \(Self.citar(gatilho))\nHelp if there is a question, a request, a doubt, a problem or a topic where information or a suggestion would be useful, even without a question mark. Only if it is a greeting, small talk or a meaningless sentence, answer just: NADA") }
        pedir(String(gatilho.suffix(300)), f, sozinha: sozinha)
    }
    nonisolated private static func citar(_ t: String) -> String { String(decoding: (try? JSONEncoder().encode(String(t.suffix(600)))) ?? Data(), as: UTF8.self) }
    func explicar() {
        guard temFala else { aviso = L("Ainda não ouvi nada para explicar.", "Nothing heard yet to explain."); return }
        pedir(L("O que estão dizendo", "What they are saying"), L("""
        Explique a parte mais recente da conversa, em português do Brasil, exatamente neste formato:
        ENTENDA: 1 a 3 frases simples sobre o que estão dizendo e o que esperam de mim.
        TERMOS: até 3 termos técnicos, siglas ou expressões que apareceram, no formato "termo = significado curto", separados por ponto e vírgula. Se não houver, escreva "nenhum".
        """, """
        Explain the most recent part of the conversation, in English, exactly in this format, keeping the labels in capital letters:
        ENTENDA: 1 to 3 simple sentences about what they are saying and what they expect from me.
        TERMOS: up to 3 technical terms, acronyms or expressions that came up, as "term = short meaning", separated by semicolons. If there are none, write "none".
        """))
    }
    func perguntar(_ p: String) {
        pedir(p, extra: ["minha_pergunta": p], L("Responda à minha_pergunta em português do Brasil, em até 4 frases, usando a conversa se ajudar. Formato:\nRESPOSTA: texto", "Answer minha_pergunta (my question) in English, in up to 4 sentences, using the conversation if it helps. Format, keeping the label:\nRESPOSTA: text"))
    }
    /// Refaz a resposta que está na tela, com um ajuste opcional.
    func refazer(_ ajuste: String = "") {
        guard cartoes.indices.contains(indice) else { return }
        let c = cartoes[indice]
        if c.pesquisa && ajuste.isEmpty { return pesquisar(c.titulo) }
        pedir(c.titulo, extra: ["pergunta_original": c.titulo, "minha_pergunta": c.titulo, "resposta_anterior": c.bruto], c.pesquisa ? L("Responda em português. Formato:\nRESPOSTA: texto", "Answer in English. Format, keeping the label:\nRESPOSTA: text") : c.formato, ajuste: ajuste.isEmpty ? L("\nDê uma alternativa diferente da resposta_anterior.", "\nGive an alternative that differs from resposta_anterior (the previous answer).") : L("\nRefaça a resposta_anterior com este ajuste: ", "\nRewrite resposta_anterior (the previous answer) with this change: ") + ajuste)
    }
    func resumir() {
        guard temFala else { aviso = L("Ainda não ouvi nada para resumir.", "Nothing heard yet to summarize."); return }
        guard bloqueio.isEmpty else { aviso = bloqueio; return }
        tarefaResumo?.cancel(); resumo = Cartao(titulo: "")
        let fluxo = ia.pedir(conta, modeloAtual, dados(limite: 60_000) + L("""
        Resuma a conversa inteira em português do Brasil, exatamente neste formato, sem inventar nada:
        RESUMO: 2 a 5 frases com o que importa.
        DECISOES: o que foi decidido, itens separados por ponto e vírgula, ou "nenhum".
        PENDENCIAS: quem ficou de fazer o quê, itens separados por ponto e vírgula, ou "nenhum".
        """, """
        Summarize the whole conversation in English, exactly in this format, keeping the labels in capital letters and without making anything up:
        RESUMO: 2 to 5 sentences with what matters.
        DECISOES: what was decided, items separated by semicolons, or "none".
        PENDENCIAS: who agreed to do what, items separated by semicolons, or "none".
        """))
        tarefaResumo = Task {
            do { for try await t in fluxo { if !Task.isCancelled { resumo?.bruto = t } } } catch { if !Task.isCancelled { resumo?.erro = error.localizedDescription } }
            if !Task.isCancelled { resumo?.pronto = true; aquecer() }
        }
    }
    private func pedir(_ titulo: String, extra: [String: String] = [:], _ formato: String, ajuste: String = "", sozinha: Bool = false) {
        guard bloqueio.isEmpty else { aviso = bloqueio; return }
        tarefa?.cancel()
        var c = Cartao(titulo: titulo, formato: formato); let id = c.id
        if !sozinha { mostrarCartao(c) }
        pensando = true
        let fluxo = ia.pedir(conta, modeloAtual, dados(extra) + formato + ajuste)
        tarefa = Task {
            do {
                for try await t in fluxo {
                    // No automático, o cartão só aparece quando há mesmo uma resposta.
                    if sozinha, !cartoes.contains(where: { $0.id == id }) {
                        guard t.contains(":"), !t.hasPrefix("NADA"), !Task.isCancelled else { continue }
                        c.bruto = t; c.primeiro = Date().timeIntervalSince(c.inicio); mostrarCartao(c)
                    }
                    mudar(id) { $0.bruto = t; if $0.primeiro == nil { $0.primeiro = Date().timeIntervalSince($0.inicio) } }
                }
            } catch { if sozinha, !Task.isCancelled { aviso = error.localizedDescription }; mudar(id) { $0.erro = error.localizedDescription } }
            if !Task.isCancelled { pensando = false; if sozinha { Self.diario(cartoes.contains { $0.id == id } ? "mostrou a resposta" : "a IA achou que não precisava") } }
            if Task.isCancelled { cartoes.removeAll { $0.id == id && $0.bruto.isEmpty }; mudar(id) { $0.pronto = true }; return }
            mudar(id) { $0.pronto = true; $0.total = Date().timeIntervalSince($0.inicio) }; tarefa = nil; aquecer()
            if let tema = cartoes.first(where: { $0.id == id })?.bloco("PESQUISAR"), !tema.isEmpty, !tema.lowercased().hasPrefix("nada"), podePesquisar { pesquisar(tema) }
        }
    }
    func encerrar() { tarefa?.cancel(); tarefaPesquisa?.cancel(); esperas.values.forEach { $0.cancel() }; tarefaResumo?.cancel(); ia.esfriar(); sistema.parar() }

    /// Só para teste: um arquivo de áudio entra no lugar do som do Mac, em tempo real.
    private func tocarTeste(_ u: URL, _ v: Transcritor) {
        let nivel = nivelEles
        Task.detached {
            guard let f = try? AVAudioFile(forReading: u) else { return }
            while let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 4096), (try? f.read(into: b)) != nil, b.frameLength > 0 {
                v.ouvir(b); nivel.receber(pico(b)); try? await Task.sleep(for: .seconds(Double(b.frameLength) / f.processingFormat.sampleRate))
            }
            Self.ruido(v)
        }
    }
    /// Chiado baixo e contínuo, como um microfone aberto.
    nonisolated private static func ruido(_ v: Transcritor) {
        Task.detached {
            let f = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
            while let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 4800) { b.frameLength = 4800; for i in 0..<4800 { b.floatChannelData![0][i] = .random(in: -0.004...0.004) }; v.ouvir(b); try? await Task.sleep(for: .milliseconds(100)) }
        }
    }
}
