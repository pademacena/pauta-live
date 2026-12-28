import Foundation

/// Idioma da interface e das respostas. Cada texto fica com as duas versões lado a lado, no lugar em que é usado.
enum Lingua {
    static var pt = (UserDefaults.standard.string(forKey: "lingua") ?? Locale.preferredLanguages.first ?? "en").hasPrefix("pt")
    static var codigo: String { pt ? "pt" : "en" }
    static var alvo: String { pt ? "pt-BR" : "en-US" }
}
func L(_ pt: String, _ en: String) -> String { Lingua.pt ? pt : en }
