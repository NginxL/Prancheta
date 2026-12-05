import Foundation

/// Reconhece textos que parecem credenciais (chaves, tokens, senhas em
/// configuração, em comandos e em URLs). O que for reconhecido fica só na
/// memória do app, nunca vai para o disco, e aparece mascarado no painel.
///
/// Erra para o lado seguro: um falso positivo só faz o item sumir quando o app
/// fecha; um falso negativo deixa o segredo gravado.
///
/// Toda regex tem repetição limitada (ou possessiva, ancorada no começo do
/// trecho), então o custo cresce de forma linear com o tamanho do texto.
enum SecretDetector {
    struct Rule {
        let name: String
        let regex: NSRegularExpression
        /// Recebe o valor capturado e diz se parece segredo de verdade. nil: basta casar.
        let validate: ((String) -> Bool)?
    }

    private static func rule(_ name: String, _ pattern: String, ci: Bool = false, validate: ((String) -> Bool)? = nil) -> Rule {
        Rule(name: name, regex: try! NSRegularExpression(pattern: pattern, options: ci ? [.caseInsensitive] : []), validate: validate)
    }

    // Palavras que indicam segredo num nome de variável, chave ou campo.
    // "pass", "pw" e "senha" só valem como segmento inteiro (DB_PASS, ADMIN_PW),
    // não dentro de "bypass" ou "compass".
    private static let keyFamily = #"(?:api|app(?:lication)?|access|account|private|preshared|signing|master|encryption|subscription|functions|client)[_\-.]?key(?:[_\-.]?data)?"#
    private static let strongName = #"(?:password|passwd|passphrase|pwd|secret(?<![:/]secret)(?:[_\-.]?(?:access[_\-.]?)?key(?:[_\-.]?base)?|[_\-.]?id)?|token|"# + keyFamily + #"|tls\.key|client[_\-.]?secret|credentials?|pass(?<![A-Za-z]pass)|(?-i:Pass(?<=[a-z0-9]Pass))|pw(?<![A-Za-z]pw)|senha(?<![A-Za-z]senha)(?:[_\-.]?[A-Za-z0-9]{1,24})?|(?-i:Senha(?<=[a-z0-9]Senha)[A-Za-z0-9]{0,24}))"#
    private static let sep = #"(?:\\?["'])?\s{0,3}(?:=>|:=|[:=])\s{0,3}(?:[|>][+\-]?\s{1,40})?(?:\\?["'])?"#

    static let rules: [Rule] = [
        // Chaves privadas
        rule("chave privada", #"-----BEGIN (?:[A-Z0-9]{1,16} ){0,4}PRIVATE KEY(?: BLOCK)?-----|---- BEGIN SSH2 (?:ENCRYPTED )?PRIVATE KEY ----|PuTTY-User-Key-File-[0-9]{1,2}:|-----BEGIN OpenVPN Static key V[0-9]-----"#),
        // "-----BEGIN ... PRIVATE KEY" em base64 (client-key-data do kubeconfig, tls.key de Secret).
        rule("chave privada em base64", #"LS0tLS1CRUdJTi[A-Za-z0-9+/]{0,60}(?:UFJJVkFURSBLRVk|BSSVZBVEUgS0VZ|QUklWQVRFIEtFW)"#),
        rule("credencial do Docker em base64", #"eyJhdXRocyI6[A-Za-z0-9+/]{20}"#),
        rule("chave age", #"AGE-SECRET-KEY-1[QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L]{58}"#),

        // Formatos conhecidos: prefixo fixo e tamanho mínimo fixo
        rule("chave de acesso AWS", #"(?<![A-Z0-9])(?:AKIA|ASIA)[0-9A-Z]{16}(?![0-9A-Z])"#),
        rule("token de sessão AWS", #"(?<![A-Za-z0-9+/])(?:IQoJb3JpZ2luX2Vj|FwoGZXIvYXdzE|FQoGZXIvYXdzE)[A-Za-z0-9+/]{100}"#),
        rule("token do GitHub", #"(?<![A-Za-z0-9])(?:gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40})"#),
        rule("token do GitLab", #"(?<![A-Za-z0-9])(?:gl(?:pat|rt|rtr|dt|ptt|ft|cbt|oas|soat|imt|agent|ffct)-[A-Za-z0-9_\-]{20}|GR1348941[A-Za-z0-9_\-]{20})"#),
        rule("token do Slack", #"(?<![A-Za-z0-9])(?:xox[abcdeoprs]-[A-Za-z0-9\-%]{10}|xapp-[0-9]-[A-Z0-9]{8,14}-[0-9]{8,16}-[a-f0-9]{16})|hooks\.slack\.com/services/T[A-Za-z0-9]{6,14}/"#),
        rule("webhook", #"webhook\.office\.com/webhookb2/|outlook\.office\.com/webhook/|discord(?:app)?\.com/api/webhooks/[0-9]{6,24}/|api\.telegram\.org/bot[0-9]{6,12}:"#, ci: true),
        rule("chave de API do Google", #"(?<![A-Za-z0-9_\-])AIza[0-9A-Za-z_\-]{35}(?![0-9A-Za-z_\-])"#),
        rule("credencial OAuth do Google", #"(?<![A-Za-z0-9])(?:GOCSPX-[A-Za-z0-9_\-]{28}|ya29\.[A-Za-z0-9_\-]{30}|1//0[A-Za-z0-9_\-]{40})"#),
        rule("chave do Stripe", #"(?<![A-Za-z0-9])(?:[sr]k_(?:live|test)_[0-9A-Za-z]{20}|whsec_[A-Za-z0-9]{24})"#),
        rule("token do npm", #"(?<![A-Za-z0-9])npm_[A-Za-z0-9]{36}(?![A-Za-z0-9])"#),
        rule("chave de API", #"(?<![A-Za-z0-9])sk-[A-Za-z0-9_\-]{32}"#),
        rule("token do Vault", #"(?<![A-Za-z0-9])hv[sbr]\.[A-Za-z0-9_\-]{24}"#),
        rule("token do Rancher", #"(?<![A-Za-z0-9])(?:token-[a-z0-9]{5}|kubeconfig-u(?:ser)?-[a-z0-9]{5,12})[:.][a-z0-9]{54}"#),
        rule("token de serviço", [
            #"SG\.[A-Za-z0-9_\-]{22}\.[A-Za-z0-9_\-]{43}"#,         // SendGrid
            #"hf_[A-Za-z0-9]{34}"#,                                 // Hugging Face
            #"do[opr]_v1_[a-f0-9]{64}"#,                            // DigitalOcean
            #"sntry[su]_[A-Za-z0-9_\-=]{40}"#,                      // Sentry
            #"dckr_pat_[A-Za-z0-9_\-]{27}"#,                        // Docker Hub
            #"pypi-AgEIcHlwaS5vcmc[A-Za-z0-9_\-]{50}"#,             // PyPI
            #"sq[upa]_[a-f0-9]{40}"#,                               // SonarQube
            #"shp(?:at|ss|ca|pa)_[a-fA-F0-9]{32}"#,                 // Shopify
            #"NRAK-[A-Z0-9]{27}"#,                                  // New Relic
            #"gl(?:sa|c)_[A-Za-z0-9]{32}"#,                         // Grafana
            #"key-[a-f0-9]{32}(?![a-f0-9])"#,                       // Mailgun
            #"PMAK-[a-f0-9]{24}-[a-f0-9]{34}"#,                     // Postman
            #"dt0[a-z]0[1-9]\.[A-Z0-9]{24}\.[A-Z0-9]{64}"#,         // Dynatrace
            #"tskey-[a-z]{2,8}-[A-Za-z0-9]{8,24}"#,                 // Tailscale
            #"ATATT3[A-Za-z0-9_\-=]{60}"#,                          // Atlassian
            #"lin_api_[A-Za-z0-9]{40}"#,                            // Linear
            #"dp\.(?:pt|st|ct)\.[A-Za-z0-9]{40}"#,                  // Doppler
            #"AKCp[A-Za-z0-9]{69}"#,                                // JFrog
            #"HRKU-[A-Za-z0-9_\-]{58}"#,                            // Heroku
            #"(?:secret|ntn)_[A-Za-z0-9]{40}"#,                     // Notion
            #"\.atlasv1\.(?<=[A-Za-z0-9]{14}\.atlasv1\.)[A-Za-z0-9]{60}"#,  // Terraform Cloud
            #"8Q~(?<=[A-Za-z0-9_~.\-]{3}8Q~)[A-Za-z0-9_~.\-]{34}"#,  // segredo de app do Azure
        ].map { "(?:" + $0 + ")" }.joined(separator: "|")),
        rule("token do Telegram", #"(?<![0-9])[0-9]{8,10}:AA[A-Za-z0-9_\-]{33}"#),
        // JWT: só começa no início do trecho (lookbehind) e as repetições são
        // possessivas, então cada trecho é lido uma vez só.
        rule("JWT", #"(?<![A-Za-z0-9_\-])eyJ[A-Za-z0-9_\-]{8}[A-Za-z0-9_\-]*+\.eyJ[A-Za-z0-9_\-]{8}[A-Za-z0-9_\-]*+\.[A-Za-z0-9_\-]{8}"#),

        // HTTP
        rule("cabeçalho de autorização", #"\b(?:proxy-)?authorization(?:\\?["'])?\s{0,3}[:=]\s{0,3}(?:\\?["'])?(?:[A-Za-z][A-Za-z0-9\-]{1,20}\s{1,3})?([A-Za-z0-9._~+/=\-]{8,256})"#, ci: true, validate: { notReference($0) && (hasDigit($0) || anyMixedCase($0)) }),
        rule("token de autorização", #"\b(?:Bearer|Basic)\s{1,8}([A-Za-z0-9._~+/=\-]{16,64})"#, ci: true, validate: { hasDigit($0) || mixedCase($0) }),
        rule("cookie de sessão", #"\b(?:set-)?cookie(?:\\?["'])?\s{0,3}[:=]\s{0,3}(?:\\?["'])?(?:[^\s;=]{1,64}=[^\s;]{0,15};\s{0,3}){0,10}[^\s;=]{1,64}=([^\s;"']{16,256})"#, ci: true, validate: notReference),

        // URLs
        rule("URL com senha", #"://[^/\s:@]{0,128}:([^\s@]{1,256})@"#, validate: urlPassword),
        rule("credencial Oracle", #"(?:jdbc:oracle:thin:|\b(?:sqlplus|sqlldr|rman|expdp|impdp)\b[^\n|;&]{0,80}?\s["']?)[A-Za-z0-9_$#.]{1,64}/([^\s/@"']{4,128})@"#, ci: true, validate: notReference),
        rule("URL assinada", #"[?&;#](?:x-amz-signature|x-goog-signature|x-amz-security-token|signature|sig|key|code|auth|jwt|sas|session(?:id)?)=([^&\s#"']{16,256})"#, ci: true, validate: notReference),

        // nome = valor (config, env, JSON, YAML, TOML, properties)
        rule("senha em configuração", strongName + #"(?:["']?\s{0,3}[:=]\s{0,3}(?:"([^"\n]{12,256})"|'([^'\n]{12,256})')|"# + sep + #"((?:[^\s"',;\\]|\\(?!["'])){8,256}+))"#, ci: true, validate: { v in
            v.contains(" ") ? strongValue(v.replacingOccurrences(of: " ", with: "-")) : strongValue(v)
        }),
        rule("senha em configuração", #"(?:_?auth(?<![A-Za-z]auth)|key(?<![A-Za-z]key)|sig(?<![A-Za-z]sig)|session(?<![A-Za-z]session)(?:[_\-.]?id)?)"# + sep + #"([^\s"',;\\]{16,256}+)"#, ci: true, validate: { strongValue($0) && (looksRandom($0) || isLongHex($0)) }),
        // setPassword("..."), set -x TOKEN valor (fish), setenv API_KEY valor (csh)
        rule("senha em configuração", #"\bset(?:Password|Passwd|Secret|Token|ApiKey|Senha)\(\s{0,3}["']([^"'\n]{6,256})["']"#, ci: true, validate: notReference),
        rule("senha em configuração", #"\b(?:set\s{1,3}(?:-[A-Za-z]{1,3}\s{1,3}){0,2}|setenv\s{1,3})[A-Za-z0-9_]{0,40}(?:pass(?:word|wd)?|pwd|senha|secret|token|api_?key)[A-Za-z0-9_]{0,40}\s{1,3}["']?([^\s"'=]{8,256})"#, ci: true, validate: strongValue),
        // name: X_PASSWORD / value: ... (env de Deployment, task definition, app settings)
        rule("variável com segredo", #"name(?:\\?["'])?\s{0,3}[:=]\s{0,3}(?:\\?["'])?[A-Za-z0-9_.\-]{0,40}(?:pass(?:word|wd)?|pwd|senha|secret|token|api[_\-]?key|credential)[A-Za-z0-9_.\-]{0,40}(?:\\?["'])?\s{0,3},?\s{0,40}(?:\\?["'])?value(?:\\?["'])?\s{0,3}[:=]\s{0,3}(?:\\?["'])?([^\s"',;}\\]{8,256})"#, ci: true, validate: strongValue),
        rule("senha em XML", #"<[A-Za-z0-9_.:\-]{0,40}(?:pass(?:word|wd)?|pwd|senha|secret|token|api[_\-]?key)[A-Za-z0-9_.:\-]{0,40}>\s{0,8}([^<\s]{8,256})\s{0,8}</|(?:pass(?:word|wd)?|pwd|senha|secret|token|api[_\-]?key)[A-Za-z0-9_.\-]{0,20}["']\s{1,4}value\s{0,2}=\s{0,2}["']([^"']{8,256})["']"#, ci: true, validate: strongValue),

        // Linha de comando
        rule("senha em comando", #"(?<![A-Za-z0-9])--?(?:[a-z0-9]{1,20}-){0,3}(?:pass(?:word|wd|phrase)?|pwd|senha|secret|token|api-?key)\s{1,3}["']?([^\s"']{8,256})"#, ci: true, validate: { !$0.hasPrefix("-") && strongValue($0) }),
        rule("senha em comando", #"\b(?:mysql(?:dump|admin)?|7z)\b[^\n|;&]{0,200}?\s-p([^\s"']{6,256})|\b(?:sshpass\s{1,3}-p|docker\s{1,3}login\b[^\n|;&]{0,200}?\s-p|redis-cli\b[^\n|;&]{0,200}?\s-a|ldap(?:search|modify|add|whoami)\b[^\n|;&]{0,300}?\s-w|sqlcmd\b[^\n|;&]{0,200}?\s-P|ipmitool\b[^\n|;&]{0,200}?\s-P|mongo(?:sh|dump|restore)?\b[^\n|;&]{0,200}?\s-p|az\s{1,3}login\b[^\n|;&]{0,200}?\s-p)\s{1,3}["']?([^\s"']{6,256})"#, validate: notReference),
        rule("senha em comando", #"\b(?:curl|wget|http|https)\b[^\n|;&]{0,300}?\s(?:-u|-a|--user|--auth|--proxy-user)\s{1,3}["']?[^\s:"']{1,64}:([^\s"']{4,256})"#, validate: notReference),
        rule("senha em comando", #"\s/p:([^\s"']{6,256})|-pass(?:in|out)?\s{1,3}pass:([^\s"']{4,256})|\s-U\s{1,3}[^\s%]{1,64}%([^\s"']{4,256})|\bvault\s{1,3}login\s{1,3}([^\s\-][^\s]{15,256})"#, validate: notReference),
        rule("senha em comando", #"ConvertTo-SecureString\s{1,3}(?:-String\s{1,3})?["']([^"']{6,256})["']|\bhtpasswd\s{1,3}-[A-Za-z]{0,6}b[A-Za-z]{0,6}\s{1,3}\S{1,200}\s{1,3}\S{1,64}\s{1,3}([^\s"']{6,256})|\bsnmp(?:walk|get|bulkwalk|set)\b[^\n|;&]{0,200}?\s-[AX]\s{1,3}([^\s"']{8,256})|\becho\s{1,3}["']?([^\s"'|]{8,256})["']?\s{0,3}\|\s{0,3}(?:sudo\s{1,3}-S|[^\n|;&]{0,200}--password-stdin)|\bnet\s{1,3}use\b[^\n|;&]{0,200}?/user:\S{1,64}\s{1,3}([^\s"']{6,256})"#, validate: notReference),

        // Sintaxe separada por espaço (.netrc, equipamentos de rede) e frases
        rule("senha em configuração", #"\b(?:password|passwd|senha|aws_secret_access_key|aws_session_token|psksecret|passphrase|snmp-server\s{1,3}community|r[ow]community|pre-shared-key|key-string)\s{1,3}(?:[0-9]{1,2}\s{1,3}|ENC\s{1,3}|ascii-text\s{1,3})?["']?([^\s"']{8,256})|\b(?:enable|privilege\s{1,3}[0-9]{1,2})\s{1,3}secret\s{1,3}(?:[0-9]{1,2}\s{1,3})?([^\s"']{8,256})"#, ci: true, validate: { !$0.hasPrefix("-") && strongValue($0) }),
        rule("número de cartão", #"(?<![0-9])([0-9](?:[ \-]?[0-9]){12,18})(?![0-9])"#, validate: isCardNumber),
        rule("senha em frase", #"\b(?:password|senha|passwd|pwd|pass|pw)\s{0,3}(?:d[oae]s?\s{1,3}[^\s]{1,24}\s{1,3})?(?:é|eh|is|=|:|->)\s{1,3}["']?([^\s"']{6,256})"#, ci: true, validate: { hasDigit($0) && notReference($0) }),
    ]

    // MARK: Validadores

    static func hasDigit(_ v: String) -> Bool { v.unicodeScalars.contains { $0.value >= 48 && $0.value <= 57 } }

    static func mixedCase(_ v: String) -> Bool {
        let up = v.unicodeScalars.filter { $0.value >= 65 && $0.value <= 90 }.count
        let lo = v.unicodeScalars.filter { $0.value >= 97 && $0.value <= 122 }.count
        guard up >= 2, lo >= 2 else { return false }
        return transitionRatio(Array(v.unicodeScalars)) >= 0.4
    }

    static func anyMixedCase(_ v: String) -> Bool {
        let up = v.unicodeScalars.filter { $0.value >= 65 && $0.value <= 90 }.count
        let lo = v.unicodeScalars.filter { $0.value >= 97 && $0.value <= 122 }.count
        return up >= 1 && lo >= 1 && !(up == 1 && v.unicodeScalars.first.map { $0.value >= 65 && $0.value <= 90 } == true)
    }

    private static let referenceRegex = try! NSRegularExpression(pattern: #"^(?:\$\{?[A-Za-z_][A-Za-z0-9_.:\-]*\}?[)"']?|\$\(.*|\$\{\{.*|\{\{.*|<[^>]{0,80}>?|%[A-Za-z_][A-Za-z0-9_]*%|#\{.*|\*{3,}.*|[xX]{6,}|\.{3,}|•+|[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*){1,6}[,;)]?|[A-Za-z_][A-Za-z0-9_.]*\(.*)$"#)
    private static let placeholderWords = ["password", "passwd", "senha", "secret", "token", "redacted", "changeme", "change-me", "example", "exemplo", "placeholder", "your-", "your_", "undefined"]
    private static let placeholderExact: Set<String> = ["todo", "dummy", "sample", "null", "none", "nil", "true", "false", "changeit"]

    /// Não é referência a variável, template, chamada de função, caminho de objeto nem caminho de arquivo.
    static func notReference(_ v: String) -> Bool {
        if referenceRegex.firstMatch(in: v, range: NSRange(v.startIndex..., in: v)) != nil { return false }
        // Caminho de arquivo: começa com /, ~/, ./ ou ../ e tem cara de palavras.
        if v.hasPrefix("/") || v.hasPrefix("~/") || v.hasPrefix("./") || v.hasPrefix("../") {
            return transitionRatio(Array(v.unicodeScalars)) >= 0.45
        }
        return true
    }

    /// Valor de um campo com nome sensível: tem dígito ou símbolo, não é referência e não é marcador.
    static func strongValue(_ v: String) -> Bool {
        guard v.unicodeScalars.contains(where: { "0123456789!@#$%^&*+/=_-".unicodeScalars.contains($0) }) || (v.count >= 16 && mixedCase(v)) else { return false }
        guard notReference(v) else { return false }
        let low = v.lowercased()
        return !placeholderExact.contains(low) && !placeholderWords.contains { low.contains($0) }
    }

    /// Senha dentro de URL: não é referência nem marcador; se tiver "/", o que vem antes não pode ser só a porta.
    static func urlPassword(_ v: String) -> Bool {
        guard notReference(v), !["password", "senha", "pass", "pwd", "secret", "xxx", "***"].contains(v.lowercased()) else { return false }
        if let slash = v.firstIndex(of: "/") {
            let head = v[..<slash]
            if head.isEmpty || head.allSatisfy({ $0.isNumber }) { return false }
            if v.contains("://") { return false }
        }
        return true
    }

    /// Número de cartão: 15 ou 16 dígitos (19 em alguns de débito), começa
    /// como as bandeiras (3 a 6) e passa no dígito verificador (Luhn).
    static func isCardNumber(_ v: String) -> Bool {
        let digits = v.unicodeScalars.filter { $0.value >= 48 && $0.value <= 57 }.map { Int($0.value - 48) }
        guard [15, 16, 19].contains(digits.count), (3...6).contains(digits[0]) else { return false }
        guard Set(digits).count >= 4 else { return false }
        var sum = 0
        for (i, d) in digits.reversed().enumerated() {
            sum += i % 2 == 1 ? (d * 2 > 9 ? d * 2 - 9 : d * 2) : d
        }
        return sum % 10 == 0
    }

    // MARK: Detecção

    /// Textos maiores que o dobro disso (em unidades UTF-16) são avaliados pelo
    /// começo e pelo fim. A captura roda fora da thread principal, mas um texto
    /// de vários MB não pode segurar a fila por minutos.
    static let windowUnits = 512 * 1024

    /// Nome do tipo de segredo encontrado, ou nil.
    static func detect(_ text: String, window: Int = windowUnits) -> String? {
        let ns = text as NSString
        if ns.length <= 2 * window { return scan(text) }
        return scan(ns.substring(to: window)) ?? scan(ns.substring(from: ns.length - window))
    }

    private static func scan(_ sample: String) -> String? {
        let ns = NSString(string: sample)   // cópia em UTF-16: acesso direto para a regex
        let range = NSRange(location: 0, length: ns.length)
        for rule in rules {
            guard let validate = rule.validate else {
                if rule.regex.firstMatch(in: ns as String, range: range) != nil { return rule.name }
                continue
            }
            var found = false
            var tries = 0
            rule.regex.enumerateMatches(in: ns as String, range: range) { m, _, stop in
                guard let m else { return }
                tries += 1
                for g in 1..<m.numberOfRanges where m.range(at: g).location != NSNotFound {
                    if validate(ns.substring(with: m.range(at: g))) { found = true; stop.pointee = true; return }
                }
                if tries >= 2000 { stop.pointee = true }   // teto de candidatos por regra
            }
            if found { return rule.name }
        }
        if isLongHex(sample) { return "sequência hexadecimal" }
        if looksLikeRecoveryPhrase(sample) { return "frase de recuperação BIP39" }
        if looksLikeHumanPassword(sample) { return "senha" }
        return looksRandom(sample) ? "texto aleatório" : nil
    }

    // MARK: Máscara

    private static let pemHeader = try! NSRegularExpression(pattern: #"^-----BEGIN (?:[A-Z0-9]{1,16} ){0,4}PRIVATE KEY(?: BLOCK)?-----"#)
    private static let publicPrefixes = ["github_pat_", "ghp_", "gho_", "ghu_", "ghs_", "ghr_", "glpat-", "glrt-", "gldt-", "xoxb-", "xoxp-", "AKIA", "ASIA", "AIza", "sk-", "npm_", "eyJ", "hvs."]

    /// Versão mascarada para exibir no painel. Nunca mostra nada do segredo:
    /// só o cabeçalho PEM ou um prefixo de formato conhecido, que é público.
    static func mask(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = String(String.UnicodeScalarView(trimmed.unicodeScalars.prefix(64)))
        if let m = pemHeader.firstMatch(in: head, range: NSRange(head.startIndex..., in: head)) {
            return (head as NSString).substring(with: m.range)
        }
        for prefix in publicPrefixes where head.hasPrefix(prefix) {
            return prefix + "••••••••"
        }
        return "••••••••"
    }

    // MARK: Valor solto

    private static func transitionRatio(_ s: [Unicode.Scalar]) -> Double {
        guard s.count > 1 else { return 0 }
        func k(_ c: Unicode.Scalar) -> Int {
            let p = c.properties
            if p.isUppercase { return 0 }
            if p.isLowercase { return 1 }
            if p.numericType != nil { return 2 }
            return 3
        }
        var t = 0
        var prev = k(s[0])
        for c in s.dropFirst() { let cur = k(c); if cur != prev { t += 1 }; prev = cur }
        return Double(t) / Double(s.count - 1)
    }

    /// Fração das letras que estão em pedaços com cara de palavra ("get",
    /// "User", "Factor": maiúscula opcional, duas ou mais minúsculas e uma vogal). Em
    /// identificadores de código (getUserById2, iPhone15ProMax) passa da metade;
    /// em texto gerado ao acaso fica bem abaixo disso.
    private static func wordLetterFraction(_ s: [Unicode.Scalar]) -> Double {
        var letters = 0, inWords = 0, i = 0
        while i < s.count {
            let p = s[i].properties
            guard p.isAlphabetic else { i += 1; continue }
            var j = p.isUppercase ? i + 1 : i
            let lowerStart = j
            while j < s.count, s[j].properties.isLowercase { j += 1 }
            if j == i { j = i + 1 }
            let length = j - i
            letters += length
            if length >= 3 && j - lowerStart >= 2 && s[i..<j].contains(where: { "aeiouyAEIOUY".unicodeScalars.contains($0) }) {
                inWords += length
            }
            i = j
        }
        return letters == 0 ? 0 : Double(inWords) / Double(letters)
    }

    private static let hexToken = try! NSRegularExpression(pattern: #"^(?:0[xX])?([0-9a-fA-F]{32,4096})$"#)

    /// Hexadecimal solto com 32 ou mais dígitos: chave de API (Datadog, Meraki,
    /// Zabbix) e hash de commit têm a mesma cara, e na dúvida fica na memória.
    /// Só dígitos (chave de NF-e, código de barras) não conta.
    static func isLongHex(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.utf16.count <= 4098, let m = hexToken.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return false }
        let hex = (t as NSString).substring(with: m.range(at: 1)).unicodeScalars
        let letters = hex.filter { $0.properties.isAlphabetic }.count
        return letters >= 2 && hex.count - letters >= 2 && Set(hex).count >= 10
    }

    private static let userAtHost = try! NSRegularExpression(pattern: #"^[A-Za-z0-9_\-]{1,64}@[A-Za-z0-9\-]*[A-Za-z][A-Za-z0-9\-]*$"#)

    /// Sequências BIP39 com 12, 15, 18, 21 ou 24 palavras em inglês.
    static func looksLikeRecoveryPhrase(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard [12, 15, 18, 21, 24].contains(words.count) else { return false }
        return words.allSatisfy { BIP39Wordlist.all.contains(String($0)) }
    }

    /// Senha escolhida por gente ("Empresa@2026", "Summer2026!Admin", "P@ssw0rd123!"):
    /// uma palavra só, com letra, dígito e um destes símbolos: ! @ $ % & *.
    /// Ponto, barra, dois-pontos e igual ficam de fora (caminhos, URLs, e-mails,
    /// parâmetros), e usuario@servidor também.
    static func looksLikeHumanPassword(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = t.unicodeScalars
        guard (8...64).contains(s.count), let first = s.first, !"@#$".unicodeScalars.contains(first) else { return false }
        guard !s.contains(where: { $0.properties.isWhitespace || "./:\\=,;<>()[]{}\"'`|".unicodeScalars.contains($0) }) else { return false }
        guard s.contains(where: { $0.properties.isAlphabetic }), s.contains(where: { $0.value >= 48 && $0.value <= 57 }),
              s.contains(where: { "!@$%&*".unicodeScalars.contains($0) }) else { return false }
        return userAtHost.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) == nil
    }

    private static let appleStrong = try! NSRegularExpression(pattern: #"^[A-Za-z0-9]{6}-[A-Za-z0-9]{6}-[A-Za-z0-9]{6}$"#)
    private static let emailLike = try! NSRegularExpression(pattern: #"^[^@\s]{1,64}@[A-Za-z0-9.\-]{1,255}\.[A-Za-z]{2,24}$"#)
    private static let simpleSegment = try! NSRegularExpression(pattern: #"^(?:[A-Z]?[a-z]+[0-9]*|[A-Z]+[0-9]*|[0-9]+[a-z]?|v[0-9]+|(?:[A-Z][a-z]+|[a-z]{2,})(?:[A-Z][a-z]+){1,8}[0-9]*)$"#)
    private static let bootstrapToken = try! NSRegularExpression(pattern: #"^[a-z0-9]{6}\.[a-z0-9]{16}$"#)

    /// Senha ou token "solto": uma palavra só, sem espaços, com cara de texto
    /// gerado ao acaso.
    static func looksRandom(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = Array(t.unicodeScalars.prefix(4097))
        guard (12...4096).contains(s.count), !s.contains(where: { $0.properties.isWhitespace }) else { return false }
        if t.contains("://") { return false }
        let full = NSRange(t.startIndex..., in: t)
        if s.count <= 320, emailLike.firstMatch(in: t, range: full) != nil { return false }

        var upper = 0, lower = 0, digit = 0, other = 0, hexLetters = 0
        var distinct = Set<Unicode.Scalar>()
        for c in s {
            distinct.insert(c)
            let p = c.properties
            if p.isUppercase { upper += 1 } else if p.isLowercase { lower += 1 } else if p.numericType != nil { digit += 1 } else { other += 1 }
            if "abcdefABCDEF".unicodeScalars.contains(c) { hexLetters += 1 }
        }
        let n = s.count
        guard distinct.count >= min(10, Int(Double(n) * 0.6)) else { return false }
        let letters = upper + lower

        // Senha forte gerada pela Apple: xxxxxx-xxxxxx-xxxxxx, com uma maiúscula e um dígito.
        if n == 20, upper == 1, digit == 1, appleStrong.firstMatch(in: t, range: full) != nil { return true }

        // Identificador estruturado (Web01-App02, TLSv1.3-AES256-GCM-SHA384): a
        // maior parte dos caracteres está em pedaços simples (palavra, SIGLA, número).
        if other > 0 {
            var simple = 0, alnum = 0
            for seg in t.split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
                alnum += seg.count
                let str = String(seg)
                if simpleSegment.firstMatch(in: str, range: NSRange(str.startIndex..., in: str)) != nil { simple += seg.count }
            }
            if alnum > 0, Double(simple) / Double(alnum) > 0.5 { return false }
        }

        let ratio = transitionRatio(s)
        let classes = [upper, lower, digit, other].filter { $0 > 0 }.count
        if upper > 0 && lower > 0 {
            // Identificador de código em camelCase: as letras formam palavras.
            // Só vale para os curtos; nos longos a trava custaria mais segredos do que salva.
            if n <= 24, letters >= 4, wordLetterFraction(s) >= 0.5 { return false }
            // maiúsculas + minúsculas + (dígito ou símbolo)
            return classes >= 3 && ratio >= 0.5
        }
        // Só minúsculas e dígitos, ou só maiúsculas e dígitos: vale o maior pedaço
        // alfanumérico. Hexadecimal fica com isLongHex.
        if n == 23, digit >= 2, letters - hexLetters >= 2, bootstrapToken.firstMatch(in: t, range: full) != nil { return true }
        let segs = t.split(whereSeparator: { !($0.isLetter || $0.isNumber) })
        guard let seg = segs.max(by: { $0.count < $1.count }), seg.count >= 20 else { return false }
        let u = Array(seg.unicodeScalars)
        let d = u.filter { $0.properties.numericType != nil }.count
        let nonHex = u.filter { $0.properties.isAlphabetic && !"abcdefABCDEF".unicodeScalars.contains($0) }.count
        return d >= 3 && nonHex >= 3 && transitionRatio(u) >= 0.25
    }
}
