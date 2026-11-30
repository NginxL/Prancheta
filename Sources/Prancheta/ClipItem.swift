import AppKit

/// Tipo principal de um item do histórico (define ícone, preview e busca).
enum ClipKind: String, Codable {
    case text
    case link
    case image
    case files

    /// Tipo desconhecido (índice gravado por uma versão mais nova) vira texto,
    /// em vez de invalidar o índice inteiro.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ClipKind(rawValue: raw) ?? .text
    }
}

/// Representações guardadas de um item copiado: uma lista de itens do
/// pasteboard, cada um com o mapa tipo UTI -> bytes. Restaurar isso no
/// NSPasteboard devolve o conteúdo com a mesma fidelidade de quando foi copiado.
typealias ClipPayload = [[String: Data]]

/// Metadados de um item do histórico. O conteúdo em si (payload) fica em disco,
/// exceto o dos segredos, que fica só na memória.
struct ClipItem: Codable, Identifiable, Equatable {
    var id: UUID
    var date: Date
    var pinned: Bool
    var kind: ClipKind
    /// Texto exibido e usado na busca (cortado para não pesar na memória).
    var preview: String
    /// Informação extra, ex.: "1920 x 1080" ou "3 arquivos".
    var detail: String?
    var sourceApp: String?
    var sourceBundleID: String?
    /// Hash do conteúdo principal, usado para não duplicar itens iguais.
    var hash: String
    var hasRichText: Bool
    var byteSize: Int
    var filePaths: [String]?
    /// Tipo de segredo reconhecido (ex.: "token do GitHub"). Itens com isso
    /// preenchido não são gravados em disco nem podem ser fixados.
    var secretKind: String? = nil
    /// Resumo (SHA-256) de todas as representações guardadas. Serve para não
    /// regravar o mesmo conteúdo e para conferir o arquivo antes de colar.
    var payloadHash: String? = nil

    var isSecret: Bool { secretKind != nil }
}

/// Decodifica um elemento de lista sem derrubar a lista inteira quando ele
/// estiver danificado: o elemento inválido vira nil.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// Resultado de uma leitura do pasteboard, ainda não gravado no histórico.
struct CapturedClip {
    var item: ClipItem
    var payload: ClipPayload
    var thumbnail: Data?
}
