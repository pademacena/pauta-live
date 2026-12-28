import Foundation
import Security

/// Chaves de API ficam só nas Chaves do macOS. Cada uma vale para uma conta e um endereço.
enum Chaves {
    private static func busca(_ c: Comando) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.opaulodev.pauta" + (emTeste ? ".teste" : ""), kSecAttrAccount as String: "\(c.nome)|\(c.url ?? "")"]
    }
    static func ler(_ c: Comando) throws -> String {
        var r: CFTypeRef?
        let s = SecItemCopyMatching(busca(c).merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &r)
        if s == errSecItemNotFound { return "" }
        guard s == errSecSuccess, let d = r as? Data else { throw Falha(L("O macOS não liberou a chave de \(c.nome) (código \(s)).", "macOS did not release the key for \(c.nome) (code \(s)).")) }
        return String(decoding: d, as: UTF8.self)
    }
    static func guardar(_ c: Comando, _ chave: String) throws {
        apagar(c)
        guard !chave.isEmpty else { return }
        let s = SecItemAdd(busca(c).merging([kSecValueData as String: Data(chave.utf8), kSecAttrLabel as String: "Pauta: \(c.nome)"]) { $1 } as CFDictionary, nil)
        if s != errSecSuccess { throw Falha(L("Não consegui guardar a chave nas Chaves do macOS (código \(s)).", "Could not save the key to the macOS Keychain (code \(s)).")) }
    }
    static func apagar(_ c: Comando) { SecItemDelete(busca(c) as CFDictionary) }
}

/// Contas por HTTP: API da Anthropic e qualquer serviço compatível com a da OpenAI (OpenAI, Ollama, LM Studio…).
enum API {
    static let anthropic = "https://api.anthropic.com/v1", openai = "https://api.openai.com/v1", ollama = "http://localhost:11434/v1"

    /// Redirecionamento poderia levar a chave e a conversa para outro endereço; é recusado.
    private final class SemDesvio: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler f: @escaping (URLRequest?) -> Void) { f(nil) }
    }
    private static let sessao: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60; c.timeoutIntervalForResource = 180; c.httpShouldSetCookies = false
        return URLSession(configuration: c, delegate: SemDesvio(), delegateQueue: nil)
    }()

    private static func neste(_ h: String) -> Bool { ["localhost", "127.0.0.1", "::1", "[::1]"].contains(h) }
    private static func redeLocal(_ h: String) -> Bool {
        var a = in_addr(); guard inet_pton(AF_INET, h, &a) == 1 else { return false }
        let n = UInt32(bigEndian: a.s_addr), o = (n >> 24, (n >> 16) & 255)
        return o.0 == 10 || o == (192, 168) || (o.0 == 172 && (16...31).contains(o.1)) || (o.0 == 100 && (64...127).contains(o.1))
    }
    /// Fora deste Mac, só https. Sem chave, aceita http na rede de casa (um Ollama em outro computador, por exemplo).
    static func endereco(_ bruto: String, comChave: Bool) throws -> String {
        var t = bruto.trimmingCharacters(in: .whitespacesAndNewlines); while t.hasSuffix("/") { t.removeLast() }
        guard let u = URLComponents(string: t), let h = u.host, !h.isEmpty, u.user == nil, u.password == nil, u.query == nil, u.fragment == nil else { throw Falha(L("Endereço inválido. Exemplo: https://servidor.com/v1", "Invalid address. Example: https://server.com/v1")) }
        guard u.scheme == "https" || (u.scheme == "http" && (neste(h) || (!comChave && redeLocal(h)))) else {
            throw Falha(L("Use https. Sem criptografia, só neste Mac ou, sem chave, na rede local.", "Use https. Unencrypted addresses only work on this Mac or, without a key, on your local network."))
        }
        return t
    }

    private static func requisicao(_ c: Comando, _ caminho: String, _ corpo: [String: Any]? = nil) throws -> URLRequest {
        let chave = try Chaves.ler(c), base = try endereco(c.url ?? "", comChave: !chave.isEmpty)
        guard let u = URL(string: base + caminho) else { throw Falha(L("Endereço inválido.", "Invalid address.")) }
        var r = URLRequest(url: u)
        if c.tipo == .anthropic { r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version"); r.setValue(chave, forHTTPHeaderField: "x-api-key") }
        else if !chave.isEmpty { r.setValue("Bearer " + chave, forHTTPHeaderField: "Authorization") }
        if let corpo { r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONSerialization.data(withJSONObject: corpo) }
        return r
    }
    private static func falha(_ c: Comando, _ s: Int, _ d: Data) -> Falha {
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        let m = String(((j?["error"] as? [String: Any])?["message"] as? String ?? j?["error"] as? String ?? "").prefix(250))
        switch s {
        case 0: return Falha(L("\(c.nome) interrompeu a resposta.", "\(c.nome) interrupted the answer.") + (m.isEmpty ? "" : " " + m))
        case 401, 403: return Falha(L("\(c.nome) recusou a chave.", "\(c.nome) rejected the key.") + (m.isEmpty ? "" : " " + m))
        case 429: return Falha(L("\(c.nome) está no limite de uso.", "\(c.nome) hit its usage limit.") + (m.isEmpty ? "" : " " + m))
        default: return Falha(L("\(c.nome) respondeu com erro \(s).", "\(c.nome) returned error \(s).") + (m.isEmpty ? "" : " " + m))
        }
    }
    private static func rede(_ c: Comando, _ e: Error) -> Error {
        guard let u = e as? URLError, u.code != .cancelled else { return e }
        return Falha(c.url == ollama ? L("O Ollama não está aberto neste Mac.", "Ollama is not running on this Mac.") : L("Não consegui falar com \(c.nome). \(u.localizedDescription)", "Could not reach \(c.nome). \(u.localizedDescription)"))
    }

    static func modelos(_ c: Comando) async throws -> [ModeloIA] {
        do {
            let (d, r) = try await sessao.data(for: requisicao(c, c.tipo == .anthropic ? "/models?limit=100" : "/models"))
            let s = (r as? HTTPURLResponse)?.statusCode ?? 0
            guard s == 200 else { throw falha(c, s, d) }
            let l = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["data"] as? [[String: Any]] ?? []
            if c.tipo == .anthropic {
                return l.compactMap { m in (m["id"] as? String).map { ModeloIA(id: $0, nome: m["display_name"] as? String ?? $0, esforco: (((m["capabilities"] as? [String: Any])?["effort"] as? [String: Any])?["low"] as? [String: Any])?["supported"] as? Bool == true) } }
            }
            // A lista mistura modelos de voz, imagem e busca, que não conversam por texto.
            let fora = ["embed", "whisper", "tts", "dall-e", "image", "realtime", "audio", "transcribe", "moderation", "sora", "rerank"]
            return l.sorted { ($0["created"] as? Int ?? 0) > ($1["created"] as? Int ?? 0) }.compactMap { $0["id"] as? String }.filter { i in !fora.contains { i.lowercased().contains($0) } }.map { ModeloIA(id: $0, nome: $0) }
        } catch { throw rede(c, error) }
    }

    /// Entrega o texto acumulado a cada pedaço que chega.
    static func pedir(_ c: Comando, _ modelo: ModeloIA, _ pedido: String) -> AsyncThrowingStream<String, Error> {
        let sistema = sistemaIA
        var corpo: [String: Any] = ["model": modelo.id, "stream": true]
        if c.tipo == .anthropic {
            corpo["max_tokens"] = 16_000; corpo["system"] = sistema; corpo["messages"] = [["role": "user", "content": pedido]]
            if modelo.esforco { corpo["output_config"] = ["effort": "low"] }
        } else { corpo["messages"] = [["role": "system", "content": sistema], ["role": "user", "content": pedido]] }
        return AsyncThrowingStream { cont in
            let t = Task.detached {
                do {
                    let (bytes, r) = try await sessao.bytes(for: requisicao(c, c.tipo == .anthropic ? "/messages" : "/chat/completions", corpo))
                    let s = (r as? HTTPURLResponse)?.statusCode ?? 0
                    guard s == 200 else { var d = Data(); for try await b in bytes { d.append(b); if d.count > 8000 { break } }; throw falha(c, s, d) }
                    var texto = ""
                    for try await linha in bytes.lines where linha.hasPrefix("data:") {
                        guard let j = try? JSONSerialization.jsonObject(with: Data(linha.dropFirst(5).utf8)) as? [String: Any] else { continue }
                        if let e = j["error"] { throw falha(c, 0, (try? JSONSerialization.data(withJSONObject: ["error": e])) ?? Data()) }
                        let delta = c.tipo == .anthropic ? j["delta"] as? [String: Any] : (j["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any]
                        if delta?["stop_reason"] as? String == "refusal" { throw Falha(L("O modelo recusou este pedido.", "The model declined this request.")) }
                        guard let p = delta?[c.tipo == .anthropic ? "text" : "content"] as? String, !p.isEmpty else { continue }
                        texto += p
                        if let v = semRaciocinio(texto) { cont.yield(v) }
                    }
                    if (semRaciocinio(texto) ?? "").isEmpty { throw Falha(L("\(c.nome) não respondeu. Tente de novo.", "\(c.nome) did not answer. Try again.")) }
                    cont.finish()
                } catch { cont.finish(throwing: rede(c, error)) }
            }
            cont.onTermination = { _ in t.cancel() }
        }
    }
    /// Alguns modelos locais escrevem o raciocínio dentro do texto. Nulo enquanto ele não termina.
    static func semRaciocinio(_ t: String) -> String? {
        let l = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if "<think>".hasPrefix(l) && !l.isEmpty { return nil }
        guard l.hasPrefix("<think>") else { return l.isEmpty ? nil : t }
        return l.range(of: "</think>").map { String(l[$0.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
