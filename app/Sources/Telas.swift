import SwiftUI
import Translation
import UniformTypeIdentifiers

let menta = Color(red: 0.36, green: 0.86, blue: 0.68)
let tinta = Color(red: 0.03, green: 0.12, blue: 0.09)
let emTeste = UserDefaults.standard.string(forKey: "foto") != nil

/// Vidro escuro: desfoca o que está atrás, para o texto de baixo não se misturar com o nosso.
struct Vidro: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView(); v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active
        v.appearance = NSAppearance(named: .vibrantDark); return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
struct Moldura<S: InsettableShape>: ViewModifier {
    let forma: S; var opacidade = 0.72
    func body(content: Content) -> some View {
        content.background { ZStack { Vidro(); Color(red: 0.035, green: 0.04, blue: 0.045).opacity(emTeste ? 1 : opacidade) }.clipShape(forma) }
            .overlay(forma.strokeBorder(.white.opacity(0.12))).clipShape(forma)
            .foregroundStyle(.white).environment(\.colorScheme, .dark).tint(menta)
    }
}
/// "nenhum" ou "none": a IA disse que a lista está vazia.
func nada(_ s: String) -> Bool { ["nenhum", "none"].contains { s.lowercased().hasPrefix($0) } }
extension Color { static let baixo = Color.white.opacity(0.62) }

struct Icone: View {
    let nome, ajuda: String; var tamanho = 14.0; let acao: () -> Void
    @State private var sobre = false
    init(_ nome: String, _ ajuda: String, tamanho: Double = 14, _ acao: @escaping () -> Void) { self.nome = nome; self.ajuda = ajuda; self.tamanho = tamanho; self.acao = acao }
    var body: some View {
        Button(action: acao) { Image(systemName: nome).font(.system(size: tamanho, weight: .medium)).frame(width: 28, height: 28).background(.white.opacity(sobre ? 0.12 : 0), in: .circle).contentShape(.circle) }
            .buttonStyle(.plain).onHover { sobre = $0 }.help(ajuda).accessibilityLabel(ajuda)
    }
}
struct Pilula: ButtonStyle {
    var destaque = false
    @Environment(\.isEnabled) private var ligado
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 13).frame(height: 32)
            .foregroundStyle(destaque ? tinta : .white).background(destaque ? menta : .white.opacity(0.1), in: .capsule)
            .opacity(!ligado ? 0.45 : c.isPressed ? 0.7 : 1).contentShape(.capsule)
    }
}
struct Seletor<C: View>: View {
    let icone, texto, ajuda: String; @ViewBuilder let itens: C
    var body: some View {
        Menu { itens } label: { HStack(spacing: 5) { Image(systemName: icone).font(.system(size: 11)); Text(texto).lineLimit(1); Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.baixo) } }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10).frame(height: 26).background(.white.opacity(0.08), in: .capsule).help(ajuda)
    }
}

// MARK: painel da sessão

struct Sessao: View {
    @ObservedObject var m: Modelo
    let abrir: (String) -> Void
    enum Aba: String, CaseIterable { case conversa, perguntar, resumo
        var nome: String { switch self { case .conversa: L("Conversa", "Conversation"); case .perguntar: L("Perguntar", "Ask"); case .resumo: L("Resumo", "Summary") } }
        var icone: String { switch self { case .conversa: "waveform"; case .perguntar: "bubble.left"; case .resumo: "doc.text" } } }
    @State var aba = Aba(rawValue: emTeste ? Modelo.salvo("aba", "") : "") ?? .conversa
    @State private var pergunta = ""
    @State private var usarPlugins = false

    var body: some View {
        VStack(spacing: 0) {
            topo; Divider().opacity(0.5)
            Group { switch aba { case .conversa: conversa; case .perguntar: perguntar; case .resumo: resumo } }.frame(maxWidth: .infinity, maxHeight: .infinity)
            avisos; Divider().opacity(0.5); base
        }.frame(minWidth: 540, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
        .modifier(Moldura(forma: .rect(cornerRadius: 18, style: .continuous)))
        .translationTask(m.configTraducao) { await m.baixarTraducao($0) }
    }

    var topo: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(Aba.allCases, id: \.self) { a in
                    Button { aba = a } label: { Label(a.nome, systemImage: a.icone).font(.system(size: 13, weight: .medium)).padding(.horizontal, 11).frame(height: 28)
                        .foregroundStyle(aba == a ? .white : Color.baixo).background(.white.opacity(aba == a ? 0.14 : 0), in: .capsule).contentShape(.capsule) }
                        .buttonStyle(.plain).accessibilityAddTraits(aba == a ? .isSelected : [])
                }
            }.fixedSize().padding(3).background(.black.opacity(0.35), in: .capsule)
            Spacer(minLength: 4)
            Button { m.automatico.toggle() } label: { HStack(spacing: 4) { Image(systemName: "sparkles"); Text(m.pensando ? L("Pensando", "Thinking") : m.automatico ? "Auto" : "Manual") }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).frame(height: 26)
                .foregroundStyle(m.automatico ? menta : Color.baixo).background(m.automatico ? menta.opacity(0.14) : .white.opacity(0.06), in: .capsule).contentShape(.capsule) }
                .buttonStyle(.plain).fixedSize().help(m.automatico ? L("Responde sozinha quando perguntarem. Clique para responder só quando você pedir", "Answers on its own when someone asks. Click to answer only when you ask") : L("Responde só quando você pedir. Clique para responder sozinha", "Answers only when you ask. Click to answer on its own"))
            Icone(m.oculta ? "eye.slash.fill" : "eye", m.oculta ? L("Oculta para quem vê sua tela compartilhada. Clique para mostrar", "Hidden from people watching your shared screen. Click to show") : L("Aparece quando você compartilha a tela. Clique para ocultar", "Visible when you share your screen. Click to hide")) { m.oculta.toggle() }.foregroundStyle(m.oculta ? menta : .white)
            Icone("gearshape", L("Ajustes", "Settings")) { abrir("ajustes") }
            Icone("minus", L("Minimizar", "Minimize")) { abrir("bolha") }
        }.padding(.horizontal, 10).padding(.vertical, 8)
    }

    var conversa: some View {
        ScrollViewReader { r in
            ScrollView {
                VStack(spacing: 10) {
                    if m.faltaTraducao && !m.mesmaLingua { HStack { Text(L("Para traduzir, o macOS baixa o idioma uma vez.", "To translate, macOS downloads the language once.")).font(.system(size: 13)); Spacer(); Button(L("Baixar", "Download"), action: m.pedirTraducao).buttonStyle(Pilula()) } }
                    ForEach(m.trechos) { balao($0.quem, $0.texto, $0.traducao) }
                    if let p = m.parcial[.eles], !p.isEmpty { balao(.eles, p, m.parcialTraduzido).opacity(0.75) }
                    if let p = m.parcial[.voce], !p.isEmpty { balao(.voce, p, "").opacity(0.75) }
                    Color.clear.frame(height: 1).id("fim")
                }.padding(14)
            }
            .overlay { if m.trechos.isEmpty && m.parcial.isEmpty { vazio(m.ouvindo ? L("Ouvindo", "Listening") : L("Pronta para ouvir", "Ready to listen"), m.ouvindo ? L("A conversa aparece aqui quando alguém falar.", "The conversation shows up here when someone talks.") : m.mesmaLingua ? L("Entre na chamada e aperte o botão de ouvir.", "Join the call and press Listen.") : L("Entre na chamada e aperte o botão de ouvir. A tradução aparece junto com a fala.", "Join the call and press Listen. The translation appears as people talk.")) } }
            .onChange(of: m.trechos.map(\.traducao)) { DispatchQueue.main.async { r.scrollTo("fim", anchor: .bottom) } }
            .onChange(of: m.parcial) { r.scrollTo("fim", anchor: .bottom) }
            .onChange(of: m.parcialTraduzido) { r.scrollTo("fim", anchor: .bottom) }
        }
    }
    func balao(_ q: Quem, _ t: String, _ trad: String) -> some View {
        HStack(spacing: 0) {
            if q == .voce { Spacer(minLength: 60) }
            VStack(alignment: .leading, spacing: 4) {
                Text(q.nome).font(.system(size: 11, weight: .semibold)).foregroundStyle(q == .voce ? menta : Color.baixo)
                Text(trad.isEmpty ? t : trad).font(.system(size: 15 * m.escala))
                if !trad.isEmpty { Text(t).font(.system(size: 12 * m.escala)).foregroundStyle(Color.baixo) }
            }.textSelection(.enabled).padding(.horizontal, 13).padding(.vertical, 9)
            .background(q == .voce ? menta.opacity(0.16) : .white.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
            if q == .eles { Spacer(minLength: 40) }
        }
    }
    func vazio(_ t: String, _ s: String) -> some View {
        VStack(spacing: 6) { Text(t).font(.system(size: 16, weight: .semibold)); Text(s).font(.system(size: 13)).foregroundStyle(Color.baixo).multilineTextAlignment(.center) }.frame(maxWidth: 270).padding()
    }

    var perguntar: some View {
        VStack(spacing: 10) {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(m.cartoes.enumerated()), id: \.element.id) { i, c in
                        Button { m.indice = i; m.respostaAberta = true; abrir("mostrar") } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(c.titulo).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Text([c.bloco("RESPOSTA"), c.bloco("DIGA"), c.bloco("ENTENDA"), c.erro].first { !$0.isEmpty } ?? L("Pensando…", "Thinking…")).font(.system(size: 12)).foregroundStyle(Color.baixo).lineLimit(2)
                            }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading).padding(11).background(.white.opacity(0.06), in: .rect(cornerRadius: 12)).contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }.frame(maxWidth: .infinity).padding([.horizontal, .top], 14)
            }.overlay { if m.cartoes.isEmpty { vazio(L("Pergunte sobre a conversa", "Ask about the conversation"), L("Ex.: o que é um cutover? O que eles esperam de mim?", "E.g. what is a cutover? What do they expect from me?")) } }
            HStack(spacing: 8) {
                Button { usarPlugins.toggle() } label: { Image(systemName: "puzzlepiece.extension").font(.system(size: 14)).frame(width: 36, height: 36).foregroundStyle(usarPlugins ? menta : Color.baixo).background(usarPlugins ? menta.opacity(0.16) : .white.opacity(0.08), in: .circle) }
                    .buttonStyle(.plain).disabled(!m.podePesquisar).help(m.podePesquisar ? L("Pesquisar nos seus plugins", "Search your plugins") : L("Ligue um plugin em Ajustes", "Enable a plugin in Settings")).accessibilityLabel(L("Pesquisar nos plugins", "Search plugins")).accessibilityAddTraits(usarPlugins ? .isSelected : [])
                TextField(usarPlugins && m.podePesquisar ? L("O que procurar nos plugins", "What to look for in your plugins") : L("Escreva sua pergunta", "Type your question"), text: $pergunta).textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 14).frame(height: 36).background(.white.opacity(0.08), in: .capsule).onSubmit(enviar)
                Button(action: enviar) { Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).frame(width: 36, height: 36).foregroundStyle(tinta).background(menta, in: .circle) }.buttonStyle(.plain).accessibilityLabel(L("Enviar", "Send"))
            }.padding(.horizontal, 14).padding(.bottom, 12)
        }
    }
    func enviar() { let p = pergunta.trimmingCharacters(in: .whitespacesAndNewlines); guard !p.isEmpty else { return }; usarPlugins && m.podePesquisar ? m.pesquisar(p) : m.perguntar(String(p.prefix(2000))); if m.bloqueio.isEmpty { pergunta = "" } }

    var resumo: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let c = m.resumo {
                    if !c.erro.isEmpty { Text(c.erro).foregroundStyle(.orange) } else if c.bruto.isEmpty { Text(L("Resumindo…", "Summarizing…")).foregroundStyle(Color.baixo) }
                    Text(c.bloco("RESUMO")).font(.system(size: 15 * m.escala))
                    itens(L("Decisões", "Decisions"), c.bloco("DECISOES")); itens(L("Pendências", "Action items"), c.bloco("PENDENCIAS"))
                    if c.pronto { Button(L("Atualizar resumo", "Refresh summary"), action: m.resumir).buttonStyle(Pilula()) }
                }
            }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }.overlay { if m.resumo == nil { VStack(spacing: 4) { vazio(L("Resumo da conversa", "Conversation summary"), L("Junta o que importa, as decisões e quem ficou de fazer o quê.", "What matters, what was decided and who agreed to do what.")); Button(L("Gerar resumo", "Summarize"), action: m.resumir).buttonStyle(Pilula(destaque: true)) } } }
    }
    @ViewBuilder func itens(_ t: String, _ s: String) -> some View {
        if !s.isEmpty, !nada(s) {
            VStack(alignment: .leading, spacing: 6) { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(menta); ForEach(s.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }, id: \.self) { Text($0).font(.system(size: 14 * m.escala)) } }
        }
    }

    @ViewBuilder var avisos: some View {
        let t = m.bloqueio.isEmpty ? m.aviso : m.bloqueio
        if !t.isEmpty {
            HStack(spacing: 10) {
                Text(t).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                if m.problema.isEmpty && m.tipo.isEmpty { Button(L("Pessoal", "Personal")) { m.tipo = "pessoal" }.buttonStyle(Pilula()); Button(L("Empresa", "Work")) { m.tipo = "empresa" }.buttonStyle(Pilula()) }
                else if !m.bloqueio.isEmpty && !m.verificando { Button(L("Contas", "Accounts")) { abrir("ajustes") }.buttonStyle(Pilula()) }
            }.padding(.horizontal, 14).padding(.vertical, 9).background(.orange.opacity(0.13))
        }
    }

    var base: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Seletor(icone: "person.crop.circle", texto: m.conta.nome, ajuda: L("Conta que responde", "Account that answers")) {
                    Picker(L("Conta", "Account"), selection: $m.nomeConta) { ForEach(m.comandos) { Text($0.nome).tag($0.nome) } }.pickerStyle(.inline)
                    Button(L("Adicionar conta…", "Add account…"), systemImage: "plus") { abrir("ajustes") }
                }.frame(maxWidth: 150, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                Seletor(icone: "cpu", texto: (m.modelos.first { $0.id == m.modelo }?.nome ?? L("Modelo", "Model")).components(separatedBy: " (")[0], ajuda: L("Modelo", "Model")) { Picker(L("Modelo", "Model"), selection: $m.modelo) { ForEach(m.modelos) { Text($0.nome).tag($0.id) } }.pickerStyle(.inline) }
                Seletor(icone: m.tipo == "empresa" ? "building.2" : "person", texto: m.tipo == "empresa" ? L("Empresa", "Work") : m.tipo == "pessoal" ? L("Pessoal", "Personal") : L("Tipo", "Type"), ajuda: L("Tipo da conversa", "Conversation type")) { Picker(L("Tipo da conversa", "Conversation type"), selection: $m.tipo) { Text(L("Pessoal", "Personal")).tag("pessoal"); Text(L("Empresa", "Work")).tag("empresa") }.pickerStyle(.inline) }
                Spacer(minLength: 0)
                Medidor(n: m.nivelEles, icone: "speaker.wave.2.fill", nome: L("Som da chamada", "Call audio"))
                Button { m.microfone.toggle() } label: { if m.microfone { Medidor(n: m.nivelVoce, icone: "mic.fill", nome: L("Seu microfone", "Your microphone")) } else { Image(systemName: "mic.slash").font(.system(size: 12)).foregroundStyle(Color.baixo).frame(width: 24, height: 24).contentShape(.rect) } }
                    .buttonStyle(.plain).help(m.microfone ? L("Seu microfone está sendo ouvido. Clique para desligar", "Your microphone is being heard. Click to turn it off") : L("Ouvir também a sua voz (use fone)", "Also listen to your voice (use headphones)")).accessibilityLabel(L("Microfone", "Microphone"))
            }
            HStack(spacing: 8) {
                Button(action: m.alternar) {
                    HStack(spacing: 7) { Image(systemName: m.ouvindo ? "stop.fill" : "waveform"); Text(m.preparando ? L("Preparando", "Preparing") : m.ouvindo ? L("Parar", "Stop") : L("Ouvir", "Listen")) }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 32)
                        .background(m.ouvindo ? Color(red: 0.75, green: 0.18, blue: 0.2) : .white.opacity(0.16), in: .capsule).contentShape(.capsule)
                }.buttonStyle(.plain).disabled(m.preparando)
                Seletor(icone: "globe", texto: m.nomeIdioma, ajuda: L("Idioma que eles falam", "Language they speak")) { Picker(L("Eles falam", "They speak"), selection: $m.idioma) { ForEach(idiomas) { Text($0.nome).tag($0.id) } }.pickerStyle(.inline) }.disabled(m.ouvindo || m.preparando)
                Spacer(minLength: 0)
                Button(L("Explicar", "Explain"), action: m.explicar).buttonStyle(Pilula()).help("⌃⌥E")
                Button(action: m.responder) { HStack(spacing: 7) { Image(systemName: "sparkles"); Text(L("Responder", "Answer")); Text("⌃⌥R").font(.system(size: 11, weight: .medium)).opacity(0.7) } }.buttonStyle(Pilula(destaque: true))
            }
        }.padding(12)
    }
}

struct Medidor: View {
    @ObservedObject var n: Nivel; let icone, nome: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icone).font(.system(size: 10)).foregroundStyle(Color.baixo)
            HStack(spacing: 2) { ForEach(0..<5, id: \.self) { i in Capsule().fill(n.valor > Float(i) * 0.17 + 0.03 ? menta : .white.opacity(0.18)).frame(width: 3, height: 12) } }
        }.frame(height: 24).contentShape(.rect).help(nome).accessibilityLabel(nome)
    }
}

struct Bolha: View {
    @ObservedObject var m: Modelo; let abrir: () -> Void
    var body: some View {
        Image(systemName: "captions.bubble.fill").font(.system(size: 19)).foregroundStyle(m.ouvindo ? menta : .white).frame(width: 52, height: 52)
            .modifier(Moldura(forma: .circle)).contentShape(.circle).onTapGesture(perform: abrir).help(L("Abrir a Pauta", "Open Pauta")).accessibilityLabel(L("Abrir a Pauta", "Open Pauta")).accessibilityAddTraits(.isButton)
    }
}

// MARK: resposta, presa ao topo da tela

struct Resposta: View {
    @ObservedObject var m: Modelo
    let entalhe: Double, abrir: (String) -> Void, medir: (CGSize) -> Void
    @State private var altura = 80.0
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text("Pauta").font(.system(size: 13, weight: .semibold)).padding(.leading, 6)
                if m.ouvindo { Circle().fill(menta).frame(width: 6, height: 6).padding(.leading, 5).accessibilityLabel(L("Ouvindo", "Listening")) }
                Spacer()
                Icone("textformat.size.smaller", L("Diminuir texto", "Smaller text"), tamanho: 12) { m.escala = max(0.8, m.escala - 0.1) }
                Icone("textformat.size.larger", L("Aumentar texto", "Larger text")) { m.escala = min(1.6, m.escala + 0.1) }
                Icone("arrow.clockwise", L("Outra sugestão", "Another suggestion")) { m.refazer() }
                Icone("xmark", L("Fechar", "Close"), tamanho: 12) { abrir("resposta") }
            }.padding(.horizontal, 14).frame(height: max(entalhe, 34))
            if m.respostaAberta, m.cartoes.indices.contains(m.indice) {
                let c = m.cartoes[m.indice]
                ScrollView { conteudo(c).padding(.horizontal, 22).padding(.vertical, 10).onGeometryChange(for: Double.self) { $0.size.height } action: { altura = $0 } }
                    .frame(height: min(max(altura, 60), 380))
            }
            HStack(spacing: 6) {
                Icone("chevron.left", L("Resposta anterior", "Previous answer"), tamanho: 11) { m.indice += 1 }.disabled(m.indice >= m.cartoes.count - 1)
                Text("\(max(1, m.cartoes.count) - m.indice)" + L(" de ", " of ") + "\(max(1, m.cartoes.count))").font(.system(size: 12).monospacedDigit()).foregroundStyle(Color.baixo)
                Icone("chevron.right", L("Próxima resposta", "Next answer"), tamanho: 11) { m.indice -= 1 }.disabled(m.indice <= 0)
                Spacer()
                if m.respostaAberta, m.cartoes.indices.contains(m.indice), m.cartoes[m.indice].pronto, m.cartoes[m.indice].erro.isEmpty {
                    Button(L("Mais curta", "Shorter")) { m.refazer(L("mais curta", "shorter")) }.buttonStyle(Pilula()); Button(L("Mais simples", "Simpler")) { m.refazer(L("palavras mais simples", "simpler words")) }.buttonStyle(Pilula()); Button(L("Com exemplo", "With example")) { m.refazer(L("inclua um exemplo prático, em forma de proposta, sem inventar experiência", "include a practical example, phrased as a proposal, without inventing experience")) }.buttonStyle(Pilula())
                }
                Icone(m.respostaAberta ? "chevron.up" : "chevron.down", m.respostaAberta ? L("Recolher", "Collapse") : L("Expandir", "Expand"), tamanho: 11) { m.respostaAberta.toggle() }
            }.padding(.horizontal, 14).padding(.bottom, 10).padding(.top, 4)
        }.frame(width: 640).fixedSize(horizontal: false, vertical: true)
        .modifier(Moldura(forma: UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22, style: .continuous), opacidade: 0.9))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { medir($0) }
        .frame(maxHeight: .infinity, alignment: .top)
    }
    func conteudo(_ c: Cartao) -> some View {
        let diga = c.bloco("DIGA"), trad = c.bloco("TRADUCAO"), entenda = c.bloco("ENTENDA"), termos = c.bloco("TERMOS"), livre = c.bloco("RESPOSTA"), e = m.escala
        return VStack(alignment: .leading, spacing: 10) {
            Text(c.titulo).font(.system(size: 12)).foregroundStyle(Color.baixo).lineLimit(2)
            if !diga.isEmpty { Text(diga).font(.system(size: 19 * e, weight: .semibold)).lineSpacing(3) }
            if !trad.isEmpty { Text(trad).font(.system(size: 14 * e)).foregroundStyle(.white.opacity(0.8)) }
            if !entenda.isEmpty {
                if diga.isEmpty { Text(entenda).font(.system(size: 16 * e)).lineSpacing(3) }
                else { (Text(L("Querem saber: ", "They want to know: ")).foregroundStyle(menta).fontWeight(.semibold) + Text(entenda)).font(.system(size: 13 * e)) }
            }
            if !termos.isEmpty, !nada(termos) { VStack(alignment: .leading, spacing: 4) { ForEach(termos.components(separatedBy: ";"), id: \.self) { t in
                let p = t.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                if p.count == 2 { (Text(p[0] + ": ").foregroundStyle(menta).fontWeight(.semibold) + Text(p[1])).font(.system(size: 14 * e)) } else { Text(t.trimmingCharacters(in: .whitespacesAndNewlines)).font(.system(size: 14 * e)) }
            } } }
            if !livre.isEmpty { Text(livre).font(.system(size: 16 * e)).lineSpacing(3) }
            if !c.bloco("FONTES").isEmpty { Text(L("Fontes: ", "Sources: ") + c.bloco("FONTES")).font(.system(size: 12)).foregroundStyle(Color.baixo) }
            if c.pronto, !c.bruto.isEmpty, (diga + entenda + livre).isEmpty { Text(c.bruto).font(.system(size: 16 * e)) }
            if !c.erro.isEmpty { Text(c.erro).font(.system(size: 13)).foregroundStyle(.orange) }
            if !c.pronto && (diga + entenda + livre).isEmpty { HStack { ProgressView().controlSize(.small); Text(c.passo.isEmpty ? L("Pensando…", "Thinking…") : c.passo + "…").foregroundStyle(Color.baixo) } }
        }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
}

func escolherPasta() -> URL? { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.level = .modalPanel; return p.runModal() == .OK ? p.url : nil }

// MARK: primeira vez

struct Comeco: View {
    @ObservedObject var m: Modelo
    let contas, pronto: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Ajuda ao vivo nas suas conversas", "Live help in your conversations")).font(.system(size: 24, weight: .semibold))
                Text(L("Dá para mudar tudo depois, em Ajustes.", "You can change all of this later in Settings.")).foregroundStyle(Color.baixo)
            }
            linha(L("Seu idioma", "Your language"), L("Interface, traduções e respostas", "Interface, translations and answers")) { Picker("", selection: $m.lingua) { Text("Português").tag("pt"); Text("English").tag("en") }.pickerStyle(.segmented).fixedSize() }
            linha(L(L("Eles falam", "They speak"), "They speak"), L("O idioma que a Pauta vai ouvir", "The language Pauta will listen to")) { Picker("", selection: $m.idioma) { ForEach(idiomas) { Text($0.nome).tag($0.id) } }.fixedSize() }
            linha(L("Quem responde", "Who answers"), m.problema.isEmpty ? L("Conta pronta", "Account ready") : m.problema, alerta: !m.problema.isEmpty && !m.verificando) {
                VStack(alignment: .trailing, spacing: 8) {
                    Picker("", selection: $m.nomeConta) { ForEach(m.comandos) { Text($0.nome).tag($0.nome) } }.fixedSize()
                    Button(L("Usar chave de API ou Ollama", "Use an API key or Ollama"), action: contas).buttonStyle(Pilula())
                }
            }
            linha(L("Pasta para consulta (opcional)", "Reference folder (optional)"), m.pasta.isEmpty ? L("Só com o Claude Code, e só para leitura", "Claude Code only, and read-only") : m.pasta) { Button(L("Escolher", "Choose")) { if let u = escolherPasta() { m.pasta = u.path } }.buttonStyle(Pilula()) }
            Text(L("Avise as pessoas antes de transcrever a conversa e siga a lei do lugar e as regras da sua empresa. O áudio não é gravado; o texto vai para a conta escolhida quando a Pauta responde.", "Tell people before you transcribe a conversation, and follow local law and your company's rules. Audio is not recorded; the text goes to the account you choose when Pauta answers.")).font(.system(size: 12)).foregroundStyle(Color.baixo).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); Button(L("Começar", "Start"), action: pronto).buttonStyle(Pilula(destaque: true)).keyboardShortcut(.defaultAction) }
        }.font(.system(size: 13)).labelsHidden().padding(28).padding(.top, 16).frame(width: 600, height: 520, alignment: .top)
        .background(Color(red: 0.07, green: 0.075, blue: 0.08)).foregroundStyle(.white).environment(\.colorScheme, .dark).tint(menta)
    }
    func linha(_ t: String, _ s: String, alerta: Bool = false, @ViewBuilder _ c: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 14, weight: .medium)); Text(s).font(.system(size: 12)).foregroundStyle(alerta ? .orange : Color.baixo).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0); c()
        }
    }
}

// MARK: ajustes

struct Ajustes: View {
    @ObservedObject var m: Modelo
    let sair: () -> Void
    enum Secao: String, CaseIterable { case contas, plugins, conversa, contexto, atalhos, privacidade
        var nome: String { switch self { case .contas: L("Contas", "Accounts"); case .plugins: "Plugins"; case .conversa: L("Conversa", "Conversation"); case .contexto: L("Contexto", "Context"); case .atalhos: L("Atalhos", "Shortcuts"); case .privacidade: L("Privacidade", "Privacy") } }
        var icone: String { switch self { case .contas: "person.crop.circle"; case .plugins: "puzzlepiece.extension"; case .conversa: "waveform"; case .contexto: "doc.text"; case .atalhos: "keyboard"; case .privacidade: "lock.shield" } } }
    @State private var secao = Secao(rawValue: emTeste ? Modelo.salvo("secao", "") : "") ?? .contas
    enum Novo: CaseIterable { case comando, claude, openai, ollama, outra
        var nome: String { switch self { case .comando: L(L("Comando", "Account"), "Command"); case .claude: "Claude API"; case .openai: "OpenAI API"; case .ollama: "Ollama"; case .outra: L("Outra API", "Other API") } }
        var url: String { switch self { case .claude: API.anthropic; case .openai: API.openai; case .ollama: API.ollama; default: "" } } }
    @State private var forma = Novo.comando
    @State private var chave = ""
    @State private var endereco = ""
    @State private var nome = ""
    @State private var empresa = false
    @State private var erro = ""
    @State private var testando = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Secao.allCases, id: \.self) { s in
                    Button { secao = s } label: { Label(s.nome, systemImage: s.icone).font(.system(size: 14, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).frame(height: 36)
                        .background(.white.opacity(secao == s ? 0.12 : 0), in: .rect(cornerRadius: 9)).contentShape(.rect) }.buttonStyle(.plain).accessibilityAddTraits(secao == s ? .isSelected : [])
                }
                Spacer(); Button(L("Sair da Pauta", "Quit Pauta"), action: sair).buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Color.baixo).padding(12)
            }.padding(12).padding(.top, 32).frame(width: 190).background(.black.opacity(0.25))
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(secao.nome).font(.system(size: 22, weight: .semibold))
                    switch secao { case .contas: contas; case .plugins: plugins; case .conversa: conversa; case .contexto: contexto; case .atalhos: atalhos; case .privacidade: privacidade }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(24).padding(.top, 8)
                Spacer(minLength: 0)
            }
        }.frame(width: 720, height: 500).background(Color(red: 0.07, green: 0.075, blue: 0.08)).foregroundStyle(.white).environment(\.colorScheme, .dark).tint(menta)
    }
    func texto(_ t: String) -> some View { Text(t).font(.system(size: 13)).foregroundStyle(Color.baixo).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder var contas: some View {
        texto(L("Comandos que você já usa no Terminal, com o login deles, ou uma API com a sua chave.", "Commands you already use in Terminal, with their own sign-in, or an API with your key."))
        lista
        novo
    }
    // Só rola quando a lista não cabe na janela.
    @ViewBuilder var lista: some View { if m.comandos.count > 3 { ScrollView { linhas }.frame(height: 180) } else { linhas } }
    var linhas: some View {
        VStack(spacing: 8) {
            ForEach(m.comandos) { c in
                HStack(spacing: 12) {
                    Button { m.nomeConta = c.nome } label: { HStack(spacing: 12) {
                        Image(systemName: m.nomeConta == c.nome ? "checkmark.circle.fill" : "circle").foregroundStyle(m.nomeConta == c.nome ? menta : Color.baixo)
                        VStack(alignment: .leading, spacing: 2) { Text(c.nome).font(.system(size: 14, weight: .medium, design: .monospaced)).lineLimit(1).truncationMode(.middle); Text(c.detalhe).font(.system(size: 12)).foregroundStyle(Color.baixo) }
                        Spacer()
                    }.contentShape(.rect) }.buttonStyle(.plain).help(L("Usar esta conta", "Use this account"))
                    Toggle(L("Pode receber empresa", "May receive work"), isOn: Binding(get: { c.empresa }, set: { m.liberar(c, $0) })).toggleStyle(.checkbox).font(.system(size: 12))
                    if !c.fixo { Icone("trash", L("Remover \(c.nome)", "Remove \(c.nome)"), tamanho: 12) { m.remover(c) } }
                }.padding(.horizontal, 14).padding(.vertical, 10).background(.white.opacity(0.06), in: .rect(cornerRadius: 12))
            }
        }
    }
    var novo: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Adicionar conta", "Add account")).font(.system(size: 14, weight: .semibold))
            Picker("", selection: $forma) { ForEach(Novo.allCases, id: \.self) { Text($0.nome).tag($0) } }.pickerStyle(.segmented).labelsHidden().disabled(testando).onChange(of: forma) { erro = ""; chave = ""; endereco = forma.url }
            HStack(spacing: 8) {
                switch forma {
                case .comando: campo(TextField(L("nome do comando", "command name"), text: $nome))
                case .claude, .openai: campo(SecureField(L("chave de API", "API key"), text: $chave))
                case .ollama: campo(TextField(L("endereço", "address"), text: $endereco))
                case .outra: campo(TextField("https://…/v1", text: $endereco)); campo(SecureField(L("chave, se tiver", "key, if any"), text: $chave))
                }
                Button(testando ? L("Testando…", "Testing…") : L("Adicionar", "Add"), systemImage: "plus", action: salvar).buttonStyle(Pilula(destaque: true)).disabled(testando || vazio)
            }
            Toggle(L("Pode receber conversa de trabalho (só se a empresa autorizou)", "May receive work conversations (only if your company allows it)"), isOn: $empresa).toggleStyle(.checkbox).font(.system(size: 12))
            if !erro.isEmpty { Text(erro).font(.system(size: 13)).foregroundStyle(.orange).lineLimit(3).fixedSize(horizontal: false, vertical: true) } else { texto(dica) }
        }
    }
    var vazio: Bool { (forma == .comando ? nome : forma == .claude || forma == .openai ? chave : endereco).trimmingCharacters(in: .whitespaces).isEmpty }
    var dica: String {
        switch forma {
        case .comando: L("Escreva como no Terminal. Vale alias, função ou script do Claude Code ou do Codex.", "Type it as you would in Terminal. An alias, function or script for Claude Code or Codex works.")
        case .claude, .openai: L("A chave fica nas Chaves do macOS. O uso é cobrado na sua conta da API.", "The key is stored in the macOS Keychain. Usage is billed to your API account.")
        case .ollama: L("Roda modelos no seu Mac, sem mandar a conversa para fora. Precisa do Ollama aberto.", "Runs models on your Mac, without sending the conversation out. Ollama must be running.")
        case .outra: L("Qualquer serviço compatível com a API da OpenAI.", "Any service compatible with the OpenAI API.")
        }
    }
    func campo(_ f: some View) -> some View { f.textFieldStyle(.plain).font(.system(size: 14, design: .monospaced)).padding(.horizontal, 12).frame(height: 34).background(.white.opacity(0.08), in: .rect(cornerRadius: 9)).onSubmit(salvar).disabled(testando) }
    func salvar() {
        guard !testando, !vazio else { return }
        testando = true; erro = ""
        Task {
            do {
                if forma == .comando { try await m.adicionar(nome, empresa: empresa) }
                else { try await m.adicionarAPI(forma == .outra ? "" : forma.nome, forma == .claude ? .anthropic : .compativel, url: forma == .claude || forma == .openai ? forma.url : endereco, chave: forma == .ollama ? "" : chave, empresa: empresa) }
                nome = ""; chave = ""; empresa = false
            } catch { erro = error.localizedDescription }
            testando = false
        }
    }
    @ViewBuilder var plugins: some View {
        texto(L("O que o comando \(m.conta.nome) já tem instalado. A Pauta só lê: não usa o terminal, não altera nada e não abre arquivos de senha.", "What \(m.conta.nome) already has installed. Pauta only reads: it does not use the terminal, change anything or open password files."))
        if m.conta.tipo != .claude { Text(L("Por enquanto, os plugins funcionam só com comandos do Claude Code.", "For now, plugins only work with Claude Code commands.")) }
        else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(m.fontes) { f in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) { Text(f.nome).font(.system(size: 14, weight: .medium)); Text(f.detalhe).font(.system(size: 12)).foregroundStyle(Color.baixo) }
                            Spacer()
                            Toggle(f.nome, isOn: Binding(get: { m.ligada(f) }, set: { m.ligar(f, $0) })).toggleStyle(.switch).labelsHidden().disabled(!f.utilizavel)
                        }.padding(.horizontal, 14).padding(.vertical, 10).background(.white.opacity(0.06), in: .rect(cornerRadius: 12))
                    }
                }
            }.frame(height: min(240, CGFloat(max(1, m.fontes.count)) * 62))
            .overlay { if m.fontes.isEmpty { Text(m.procurandoFontes ? L("Procurando plugins…", "Looking for plugins…") : m.erroFontes.isEmpty ? L("Nenhum plugin ou conector instalado neste comando.", "No plugin or connector installed for this command.") : m.erroFontes).font(.system(size: 13)).foregroundStyle(Color.baixo) } }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) { Text(L("Pasta que pode ser lida", "Folder it may read")).font(.system(size: 13, weight: .medium)); Text(m.pasta.isEmpty ? L("Nenhuma", "None") : m.pasta).font(.system(size: 12)).foregroundStyle(Color.baixo).lineLimit(1).truncationMode(.middle) }
                Spacer()
                Button(L("Trocar pasta", "Change folder")) { if let u = escolherPasta() { m.pasta = u.path } }.buttonStyle(Pilula())
                Button(L("Atualizar", "Refresh")) { Task { await m.atualizarFontes() } }.buttonStyle(Pilula()).disabled(m.procurandoFontes)
            }
        }
    }
    @ViewBuilder var conversa: some View {
        HStack { Text(L("Idioma da interface e das respostas", "Language for the interface and answers")); Spacer(); Picker("", selection: $m.lingua) { Text("Português").tag("pt"); Text("English").tag("en") }.pickerStyle(.segmented).labelsHidden().frame(width: 190) }
        Toggle(L("Responder sozinha quando fizerem uma pergunta", "Answer on its own when someone asks a question"), isOn: $m.automatico)
        Toggle(L("Ouvir também o meu microfone", "Also listen to my microphone"), isOn: $m.microfone)
        texto(L("Use fone com o microfone ligado. Sem fone, a voz dos outros entra duas vezes.", "Use headphones when the microphone is on. Without them, other voices come in twice."))
        Button(L("Limpar a conversa atual", "Clear the current conversation"), action: m.limpar).buttonStyle(Pilula())
    }
    @ViewBuilder var contexto: some View {
        texto(L("Escolha um arquivo de notas (.md ou .txt) para embasar as respostas: pauta, currículo, dados do projeto.", "Choose a notes file (.md or .txt) to ground the answers: agenda, résumé, project facts."))
        ScrollView {
            VStack(spacing: 8) {
                opcao("", L("Nenhuma nota", "No notes"))
                ForEach(m.notas) { n in
                    HStack(spacing: 12) {
                        opcao(n.id, n.titulo)
                        Toggle(L("De trabalho", "Work"), isOn: Binding(get: { n.empresa }, set: { v in if let i = m.notas.firstIndex(where: { $0.id == n.id }) { m.notas[i].empresa = v } })).toggleStyle(.checkbox).font(.system(size: 12))
                        Icone("trash", L("Tirar da lista", "Remove from list"), tamanho: 12) { m.removerNota(n) }
                    }
                }
            }
        }.frame(height: 260)
        Button(L("Adicionar notas", "Add notes")) { let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.allowedContentTypes = [.plainText, UTType(filenameExtension: "md") ?? .plainText]; p.level = .modalPanel; if p.runModal() == .OK { m.adicionarNotas(p.urls) } }.buttonStyle(Pilula())
    }
    func opcao(_ id: String, _ t: String) -> some View {
        Button { m.contexto = id } label: { HStack(spacing: 12) { Image(systemName: m.contexto == id ? "checkmark.circle.fill" : "circle").foregroundStyle(m.contexto == id ? menta : Color.baixo); Text(t).font(.system(size: 14)).lineLimit(1); Spacer() }.contentShape(.rect) }.buttonStyle(.plain).padding(.vertical, 6)
    }
    @ViewBuilder var atalhos: some View {
        ForEach([(L("Sugerir uma resposta", "Suggest an answer"), "⌃⌥R"), (L("Explicar o que estão dizendo", "Explain what they are saying"), "⌃⌥E"), (L("Mostrar ou esconder a Pauta", "Show or hide Pauta"), "⌃⌥P")], id: \.1) { a in HStack { Text(a.0); Spacer(); Text(a.1).font(.system(size: 13, weight: .medium)).padding(.horizontal, 9).padding(.vertical, 4).background(.white.opacity(0.1), in: .rect(cornerRadius: 6)) } }
    }
    @ViewBuilder var privacidade: some View {
        Toggle(L("Ocultar a Pauta ao compartilhar a tela", "Hide Pauta when sharing the screen"), isOn: $m.oculta)
        texto(L("Você continua vendo as janelas; quem recebe a sua tela, não. O ícone na barra de menus continua visível. Teste antes no seu app de chamada.", "You still see the windows; people watching your screen do not. The menu bar icon stays visible. Test it first in your call app."))
        Text(L("O áudio não é gravado. A transcrição e a tradução acontecem neste Mac.", "Audio is not recorded. Transcription and translation happen on this Mac."))
        Text(L("Quando você pede ajuda, ou quando a resposta automática está ligada, o texto da conversa vai para a conta escolhida.", "When you ask for help, or when automatic answers are on, the conversation text goes to the account you chose."))
        Text(L("Se faltar informação, a Pauta pesquisa nos plugins ligados, só para leitura.", "If information is missing, Pauta searches the enabled plugins, read-only."))
        Text(L("Em conversa de empresa, só as contas marcadas como “Pode receber empresa” recebem o texto.", "In work conversations, only accounts marked “May receive work” get the text."))
        Text(L("Avise as pessoas antes de transcrever a conversa e siga a lei do lugar e as regras da sua empresa.", "Tell people before you transcribe a conversation, and follow local law and your company's rules."))
    }
}
