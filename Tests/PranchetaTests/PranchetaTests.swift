import AppKit
import Testing
@testable import Prancheta

// Valores de mentira montados por partes, para nenhum token completo ficar
// escrito no código (e o push protection do GitHub não barrar o repositório).
private func rep(_ s: String, _ n: Int) -> String { String(repeating: s, count: n) }

private func luhnCard(_ prefix: String) -> String {
    var digits = prefix.compactMap { Int(String($0)) }
    var seed: UInt64 = 0x5EED
    while digits.count < 15 {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        digits.append(Int((seed >> 33) % 10))
    }
    for check in 0...9 {
        let all = digits + [check]
        var sum = 0
        for (i, d) in all.reversed().enumerated() { sum += i % 2 == 1 ? (d * 2 > 9 ? d * 2 - 9 : d * 2) : d }
        if sum % 10 == 0 { return (all.map(String.init)).joined() }
    }
    return ""
}

struct DetectorTests {
    private static let detectedSecrets: [String] = [
        "-----BEGIN " + "RSA PRIVATE KEY-----\r\nMIIEpAIBAAKCAQEA\r\n-----END RSA PRIVATE KEY-----",
        "AKIA" + rep("Q7", 8),
        "gh" + "p_" + rep("Ab1Cd2", 6),
        "glp" + "at-" + rep("aB3", 7),
        "postgres://app:Xy7#pq2Lm@db.example.com:5432/app",
        "export DB_PASSWORD='q9Lm2#Xv8Tz1'",
        "mysql -uroot -pS3nh@Forte",
        "curl -u elastic:Abc12345 https://example.com",
        "Authorization: Bearer " + rep("eY7kQ", 6),
        "Empresa@2026",
        "zerpaz-xoqfyx-Dicve5",
        rep("9c3f0e2a7b1d4c8e", 4),
        "_gitlab_session=" + rep("0123456789abcdef", 2),
        "login admin senha Abc12345",
        "setPassword(\"S3nh@Forte\")",
    ]

    @Test(arguments: detectedSecrets)
    func reconheceSegredo(_ text: String) {
        #expect(SecretDetector.detect(text) != nil, "não marcou: \(text.prefix(40))")
    }

    private static let ignoredTexts: [String] = [
        "getUserById2", "iPhone15ProMax", "OpenSSL3.0.13", "Base64UrlSafe", "Log4jConfig2",
        "35261112345678000199550010000012341000012345",   // chave de NF-e: só dígitos
        "7891234567895", "12.345.678/0001-90", "root@server01", "Build#1234-OK",
        "550e8400-e29b-41d4-a716-446655440000", "a1b2c3d", "kubectl get pods -n production",
        "Dei uma olhada nos 3 horários e o deploy rodou automático.",
        "let password: String", "password = getPassword()", "token = self.token_value",
        "4111111111111111", "SELECT * FROM pedidos WHERE id = 12345;",
    ]

    @Test(arguments: ignoredTexts)
    func ignoraTextoComum(_ text: String) {
        #expect(SecretDetector.detect(text) == nil, "marcou à toa: \(text)")
    }

    @Test func cartaoComDigitoVerificador() {
        let card = luhnCard("4539")
        #expect(SecretDetector.isCardNumber(card))
        #expect(SecretDetector.detect("Cartão: " + card + " val 12/29") == "número de cartão")
        let broken = String(card.dropLast()) + String((Int(String(card.last!))! + 1) % 10)
        #expect(!SecretDetector.isCardNumber(broken))
    }

    @Test func mascaraNaoMostraOSegredo() {
        #expect(SecretDetector.mask("Empresa@2026") == "••••••••")
        #expect(SecretDetector.mask("gh" + "p_" + rep("Ab1Cd2", 6)) == "ghp_••••••••")
        let pem = "-----BEGIN " + "RSA PRIVATE KEY-----\r\nMIIEpAIBAAKCAQEA\r\n-----END RSA PRIVATE KEY-----"
        #expect(SecretDetector.mask(pem) == "-----BEGIN RSA PRIVATE KEY-----")
    }

    @Test func custoLinear() {
        // Entradas que faziam as regex antigas levarem segundos ou minutos.
        for unit in ["a.", "pwd:", "-eyJaaaaaaaa", "basic \t "] {
            let text = String(repeating: unit, count: 100_000 / unit.count)
            let start = Date()
            _ = SecretDetector.detect(text)
            #expect(Date().timeIntervalSince(start) < 2, "lento demais com \(unit)")
        }
    }
}

struct PasteboardTests {
    @Test func contaLinhasComTodasAsQuebras() {
        #expect(Pasteboard.measure("a\r\nb\rc\nd").lines == 4)
        #expect(Pasteboard.measure("uma linha").lines == 1)
    }

    @Test func previaCortaMarcasCombinantes() {
        let hostile = "a" + String(repeating: "\u{0301}", count: 100_000)
        #expect(Pasteboard.previewText(hostile).unicodeScalars.count <= 8000)
    }

    @Test func resumoMudaComTipoOuConteudo() {
        let a: ClipPayload = [["public.utf8-plain-text": Data("x".utf8)]]
        let b: ClipPayload = [["public.html": Data("x".utf8)]]
        let c: ClipPayload = [["public.utf8-plain-text": Data("y".utf8)]]
        #expect(Pasteboard.digest(a) == Pasteboard.digest(a))
        #expect(Pasteboard.digest(a) != Pasteboard.digest(b))
        #expect(Pasteboard.digest(a) != Pasteboard.digest(c))
    }

    @Test func tiffComCadeiaLongaERecusado() {
        // Cabeçalho little-endian e 100 diretórios vazios encadeados.
        var bytes: [UInt8] = [0x49, 0x49, 0x2A, 0x00, 8, 0, 0, 0]
        for i in 0..<100 {
            let next = i == 99 ? 0 : 8 + (i + 1) * 6
            bytes += [0, 0] + [UInt8(next & 0xFF), UInt8(next >> 8 & 0xFF), 0, 0]
        }
        #expect(!Pasteboard.tiffChainIsShort(Data(bytes)))
        #expect(Pasteboard.imageSource(Data(bytes)) == nil)
    }

    @Test func imagemForaDaListaNaoChegaAoImageIO() {
        // Bytes de PSD rotulados como PNG não passam pela assinatura.
        let psd = Data([0x38, 0x42, 0x50, 0x53, 0, 1, 0, 0])
        #expect(Pasteboard.imageSource(psd) == nil)
    }

    @Test func textoDeTodosOsItens() {
        let payload: ClipPayload = [
            ["public.utf8-plain-text": Data("primeiro".utf8)],
            ["public.utf8-plain-text": Data("segundo".utf8)],
        ]
        #expect(Pasteboard.plainString(from: payload) == "primeiro\nsegundo")
    }
}

struct PreviewTests {
    @Test func marcaCaracteresInvisiveis() {
        let shown = PreviewText.visible("abc\u{202E}def\u{200B}", limit: 400)
        #expect(shown.contains("⟨U+202E⟩"))
        #expect(shown.contains("⟨U+200B⟩"))
    }

    @Test func espacosLongosNaoEscondemOResto() {
        let shown = PreviewText.visible("começo" + String(repeating: " ", count: 500) + "fim", limit: 400)
        #expect(shown.contains("fim"))
    }
}

struct IndexTests {
    @Test func itemDanificadoNaoDerrubaOIndice() throws {
        let json = """
        [{"id":"00000000-0000-0000-0000-000000000001","date":0,"pinned":false,"kind":"text","preview":"a","hash":"h","hasRichText":false,"byteSize":1},
         {"id":"isso não é uuid"},
         {"id":"00000000-0000-0000-0000-000000000002","date":0,"pinned":true,"kind":"novo-tipo","preview":"b","hash":"h2","hasRichText":false,"byteSize":1}]
        """
        let items = try JSONDecoder().decode([Lossy<ClipItem>].self, from: Data(json.utf8)).compactMap(\.value)
        #expect(items.count == 2)
        #expect(items[1].kind == .text)
    }
}

struct ReadPayloadTests {
    private func pasteboard(_ items: [NSPasteboardItem]) -> NSPasteboard {
        let pb = NSPasteboard.withUniqueName()
        pb.clearContents()
        pb.writeObjects(items)
        return pb
    }

    @Test func arquivoComTextoDiferenteDoNome() throws {
        let item = NSPasteboardItem()
        item.setString(URL(fileURLWithPath: "/tmp/relatorio.txt").absoluteString, forType: .fileURL)
        item.setString("outra coisa", forType: .string)
        let pb = pasteboard([item])
        defer { pb.releaseGlobally() }
        let raw = try #require(Pasteboard.readPayload(pb, expecting: pb.changeCount, allowRemote: false))
        #expect(raw.payload.first?["public.file-url"] != nil)
        #expect(raw.payload.first?["public.utf8-plain-text"] == nil)
    }

    @Test func conteudoDeOutroAparelho() {
        let item = NSPasteboardItem()
        item.setString("do iPhone", forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType(Pasteboard.remoteMarker))
        let pb = pasteboard([item])
        defer { pb.releaseGlobally() }
        #expect(Pasteboard.readPayload(pb, expecting: pb.changeCount, allowRemote: false) == nil)
        #expect(Pasteboard.readPayload(pb, expecting: pb.changeCount, allowRemote: true) != nil)
    }

    @Test func desisteSeAAreaMudou() {
        let item = NSPasteboardItem()
        item.setString("qualquer", forType: .string)
        let pb = pasteboard([item])
        defer { pb.releaseGlobally() }
        #expect(Pasteboard.readPayload(pb, expecting: pb.changeCount - 1, allowRemote: false) == nil)
    }
}

struct KeyboardTests {
    @MainActor
    @Test func teclaDoVNoLayoutAtual() {
        // Em QWERTY e ABNT2, "V" com ⌘ fica na posição de sempre (keycode 9).
        #expect(KeyboardLayout.keyCode(producing: "v") == 9)
    }
}
