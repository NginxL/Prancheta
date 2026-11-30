import AppKit

/// Histórico em memória (só metadados) + persistência em disco.
///
/// Layout em ~/Library/Application Support/Prancheta/:
///   index.json          lista ordenada de ClipItem
///   pins.json           ids dos itens fixados (sobrevive a um índice perdido)
///   items/<id>.plist    conteúdo de cada item (ClipPayload, plist binário)
///   thumbs/<id>.png     miniatura das imagens
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []
    /// Alguma gravação em disco falhou nesta sessão (mostrado no menu).
    @Published private(set) var diskError = false

    private var thumbCache: [UUID: NSImage] = [:]
    private let io = DispatchQueue(label: "prancheta.io", qos: .utility)
    /// Varredura do histórico já gravado atrás de segredos (lê e analisa cada item).
    private let scanQueue = DispatchQueue(label: "prancheta.varredura", qos: .utility)
    private let fm = FileManager.default

    let baseDir: URL
    private var itemsDir: URL { baseDir.appendingPathComponent("items", isDirectory: true) }
    private var thumbsDir: URL { baseDir.appendingPathComponent("thumbs", isDirectory: true) }
    private var indexURL: URL { baseDir.appendingPathComponent("index.json") }
    private var pinsURL: URL { baseDir.appendingPathComponent("pins.json") }

    /// false quando outra instância do app já está usando a mesma pasta de dados.
    private(set) var ownsLock = false
    /// Problema na pasta de dados que impede o app de abrir (mostrado num alerta).
    private(set) var startupError: String?
    private var lockFD: Int32 = -1

    /// Conteúdo dos segredos: fica só aqui, nunca vai para o disco, e some quando o app fecha.
    private var memoryPayloads: [UUID: ClipPayload] = [:]

    /// Espaço máximo ocupado pelos itens não fixados. Os mais antigos saem primeiro.
    static let diskBudget = 500 * 1024 * 1024
    /// Memória máxima para o conteúdo dos segredos. Os mais antigos saem primeiro.
    static let secretMemoryBudget = 32 * 1024 * 1024
    static let maxIndexEntries = 2000

    init() {
        var base = Self.homeDirectory()
            .appendingPathComponent("Library/Application Support/Prancheta", isDirectory: true)
        #if DEBUG
        // Só em build de depuração: pasta de dados separada para testes.
        if let custom = ProcessInfo.processInfo.environment["PRANCHETA_DATA_DIR"], custom.hasPrefix("/") {
            base = URL(fileURLWithPath: custom, isDirectory: true)
        }
        #endif
        baseDir = base
        // O histórico pode ter dado sensível: pastas só para o próprio usuário,
        // e nada de link simbólico levando a escrita (ou a limpeza) para outro lugar.
        for dir in [baseDir, itemsDir, thumbsDir] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if let problem = Self.privateDirProblem(dir) {
                startupError = problem
                return
            }
            chmod(dir.path, 0o700)
        }
        // Uma instância por pasta de dados: duas gravando o mesmo índice perdem itens.
        lockFD = open(baseDir.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lockFD >= 0 else {
            startupError = String(localized: "Não deu para abrir a trava da pasta de dados: \(String(cString: strerror(errno))).")
            return
        }
        guard flock(lockFD, LOCK_EX | LOCK_NB) == 0 else {
            if errno != EWOULDBLOCK {
                startupError = String(localized: "Não deu para travar a pasta de dados: \(String(cString: strerror(errno))).")
            }
            return
        }
        ownsLock = true
        // ...e fora do backup do Time Machine, para o histórico não se espalhar em discos externos.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var dir = baseDir
        try? dir.setResourceValues(values)
        tightenPermissions()
        load()
        protectExistingSecrets()
    }

    /// Pasta pessoal pelo banco de usuários, não pelo ambiente: CFFIXED_USER_HOME
    /// apontaria outra pasta de dados e contornaria a instância única.
    private static func homeDirectory() -> URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    private static func privateDirProblem(_ url: URL) -> String? {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return String(localized: "Não deu para criar a pasta de dados \(url.path).") }
        if (st.st_mode & S_IFMT) == S_IFLNK { return String(localized: "A pasta de dados \(url.path) é um link simbólico. Por segurança, o Prancheta não usa pasta redirecionada.") }
        if (st.st_mode & S_IFMT) != S_IFDIR { return String(localized: "\(url.path) existe e não é uma pasta.") }
        if st.st_uid != getuid() { return String(localized: "A pasta de dados \(url.path) pertence a outro usuário.") }
        return nil
    }

    // MARK: Operações

    func add(_ clip: CapturedClip) {
        var item = clip.item
        var payload = clip.payload
        if item.isSecret {
            if Settings.shared.protectSecrets {
                Self.conceal(&item, text: Pasteboard.plainString(from: payload))
                payload = Self.slim(payload, kind: item.kind)
            } else {
                item.secretKind = nil
            }
        }
        if let idx = items.firstIndex(where: { $0.hash == item.hash }) {
            // Mesmo conteúdo copiado de novo: sobe para o topo mantendo id e alfinete.
            var existing = items.remove(at: idx)
            let sameBytes = existing.payloadHash != nil && existing.payloadHash == item.payloadHash
            if existing.pinned || (sameBytes && !existing.isSecret && !item.isSecret) {
                // Item fixado não tem o conteúdo trocado (ex.: perder a formatação
                // porque o mesmo texto veio depois do Terminal). Conteúdo idêntico
                // também não é regravado: só sobe para o topo.
                existing.date = item.date
                items.insert(existing, at: 0)
                saveIndex()
                return
            }
            item.id = existing.id
        }
        items.insert(item, at: 0)
        if item.isSecret {
            deleteDiskFiles([item.id])
            memoryPayloads[item.id] = payload
            enforceSecretBudget()
        } else {
            memoryPayloads[item.id] = nil
            writePayload(payload, id: item.id)
            if let thumb = clip.thumbnail {
                thumbCache[item.id] = NSImage(data: thumb)
                let url = thumbURL(item.id)
                io.async { Self.writePrivate(thumb, to: url) }
            }
        }
        applyLimit()
        saveIndex()
    }

    /// Marca o item como segredo de memória: prévia mascarada e, no detalhe, o
    /// tipo e o tamanho (dá para notar quando o conteúdo não tem cara de token).
    private static func conceal(_ item: inout ClipItem, text: String?) {
        item.preview = SecretDetector.mask(item.preview)
        // O tipo vem do detector em português e é traduzido na hora de mostrar.
        let kind = item.secretKind ?? "segredo"
        var parts = [Bundle.main.localizedString(forKey: kind, value: kind, table: nil)]
        if let text {
            let (lines, chars) = Pasteboard.measure(text)
            if lines > 1 { parts.append(String(localized: "\(lines) linhas")) }
            parts.append(chars == 1 ? String(localized: "1 caractere") : String(localized: "\(chars.formatted()) caracteres"))
        }
        parts.append(String(localized: "só na memória"))
        item.detail = parts.joined(separator: " · ")
        item.hasRichText = false
    }

    /// Segredo de texto fica só com o texto puro: menos memória e nada de HTML
    /// ou RTF guardando cópia do mesmo conteúdo.
    private static func slim(_ payload: ClipPayload, kind: ClipKind) -> ClipPayload {
        guard kind == .text || kind == .link, let text = Pasteboard.plainString(from: payload) else { return payload }
        return [[Pasteboard.plainType: Data(text.utf8)]]
    }

    /// Mantém o conteúdo dos segredos abaixo do orçamento de memória, soltando
    /// os mais antigos (o mais recente sempre fica).
    private func enforceSecretBudget() {
        var total = 0
        var dropped: [UUID] = []
        for item in items where item.isSecret {
            let size = memoryPayloads[item.id]?.reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.count } } ?? 0
            total += size
            if total > Self.secretMemoryBudget && item.id != items.first(where: \.isSecret)?.id {
                dropped.append(item.id)
            }
        }
        guard !dropped.isEmpty else { return }
        items.removeAll { dropped.contains($0.id) }
        deleteFiles(dropped)
    }

    /// Esquece os segredos copiados há mais de `age` segundos (0: todos).
    /// Devolve os ids removidos.
    @discardableResult
    func purgeSecrets(olderThan age: TimeInterval = 0) -> [UUID] {
        let cutoff = Date().addingTimeInterval(-age)
        let ids = items.filter { $0.isSecret && $0.date <= cutoff }.map(\.id)
        guard !ids.isEmpty else { return [] }
        items.removeAll { ids.contains($0.id) }
        deleteFiles(ids)
        return ids
    }

    /// Passa para a memória os itens já gravados que parecem segredo (histórico
    /// de antes da proteção existir, de quando ela estava desligada ou de uma
    /// versão com detector mais fraco) e apaga os arquivos deles. Analisa o
    /// texto inteiro de cada item, fora da thread principal. Itens fixados
    /// ficam como estão: fixar foi escolha sua.
    func protectExistingSecrets(only ids: Set<UUID>? = nil) {
        guard Settings.shared.protectSecrets else { return }
        let candidates = items
            .filter { !$0.pinned && !$0.isSecret && ($0.kind == .text || $0.kind == .link) && (ids?.contains($0.id) ?? true) }
            .map { ($0.id, payloadURL($0.id)) }
        guard !candidates.isEmpty else { return }
        scanQueue.async { [weak self] in
            var found: [(UUID, String, ClipPayload)] = []
            for (id, url) in candidates {
                guard let data = try? Data(contentsOf: url),
                      let payload = try? PropertyListDecoder().decode(ClipPayload.self, from: data),
                      let text = Pasteboard.plainString(from: payload),
                      let kind = SecretDetector.detect(text, window: 256 * 1024) else { continue }
                found.append((id, kind, payload))
            }
            guard !found.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.moveToMemory(found) }
            }
        }
    }

    private func moveToMemory(_ found: [(UUID, String, ClipPayload)]) {
        guard Settings.shared.protectSecrets else { return }
        var moved: [UUID] = []
        for (id, kind, payload) in found {
            guard let idx = items.firstIndex(where: { $0.id == id }), !items[idx].pinned, !items[idx].isSecret else { continue }
            items[idx].secretKind = kind
            Self.conceal(&items[idx], text: Pasteboard.plainString(from: payload))
            memoryPayloads[id] = Self.slim(payload, kind: items[idx].kind)
            moved.append(id)
        }
        if !moved.isEmpty {
            deleteDiskFiles(moved)
            enforceSecretBudget()
            saveIndex()
        }
    }

    /// Item escolhido no painel: vai para o topo, como se tivesse sido copiado agora.
    func touch(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: idx)
        item.date = Date()
        items.insert(item, at: 0)
        saveIndex()
    }

    /// Devolve false quando o item não pode ser fixado (segredos ficam só na
    /// memória, e fixar daria a entender que ele sobrevive ao reinício).
    @discardableResult
    func togglePin(_ id: UUID) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == id }), !items[idx].isSecret else { return false }
        var item = items.remove(at: idx)
        item.pinned.toggle()
        if item.pinned {
            items.insert(item, at: idx)
        } else {
            // Desafixado conta como usado agora: não sai na hora pelo limite.
            item.date = Date()
            items.insert(item, at: 0)
        }
        applyLimit()
        saveIndex()
        // Fixado não passava pela varredura de segredos; desafixado passa.
        if !item.pinned { protectExistingSecrets(only: [item.id]) }
        return true
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        deleteFiles([id])
        saveIndex()
    }

    /// Limpa o histórico mantendo os itens fixados (igual ao "Limpar tudo" do Windows).
    func clearUnpinned() {
        let removed = items.filter { !$0.pinned }.map(\.id)
        items.removeAll { !$0.pinned }
        deleteFiles(removed)
        saveIndex()
    }

    var unpinnedCount: Int { items.lazy.filter { !$0.pinned }.count }

    /// Descarta os itens não fixados mais antigos além do limite de quantidade
    /// ou de espaço em disco (o item mais recente sempre fica).
    func applyLimit() {
        let limit = Settings.shared.maxItems
        var seen = 0
        var bytes = 0
        var removed: [UUID] = []
        items.removeAll { item in
            guard !item.pinned else { return false }
            seen += 1
            bytes += max(0, item.byteSize)
            if seen > limit || (seen > 1 && bytes > Self.diskBudget) {
                removed.append(item.id)
                return true
            }
            return false
        }
        if !removed.isEmpty {
            deleteFiles(removed)
            saveIndex()
        }
    }

    /// Espera as gravações pendentes terminarem (usado ao sair do app).
    func flush() {
        io.sync {}
    }

    /// Conteúdo do item. O que vem do disco é conferido contra o resumo feito na
    /// captura: arquivo trocado por outro processo não é colado.
    func payload(for id: UUID) -> ClipPayload? {
        if let inMemory = memoryPayloads[id] { return inMemory }
        guard let item = items.first(where: { $0.id == id }) else { return nil }
        let url = payloadURL(id)
        let expected = item.payloadHash
        return io.sync {
            guard let data = try? Data(contentsOf: url), data.count <= Pasteboard.totalLimit * 2,
                  let payload = try? PropertyListDecoder().decode(ClipPayload.self, from: data) else { return nil }
            if let expected { return Pasteboard.digest(payload) == expected ? payload : nil }
            // Item de versão anterior, sem resumo: só os tipos que o app guarda.
            let allowed = Set(Pasteboard.keptTypes.map(\.rawValue))
            let filtered = payload.map { $0.filter { allowed.contains($0.key) } }.filter { !$0.isEmpty }
            return filtered.isEmpty ? nil : filtered
        }
    }

    func thumbnail(for id: UUID) -> NSImage? {
        if let cached = thumbCache[id] { return cached }
        guard let data = try? Data(contentsOf: thumbURL(id)), Pasteboard.isPNG(data),
              let image = NSImage(data: data) else { return nil }
        thumbCache[id] = image
        return image
    }

    // MARK: Disco

    private func payloadURL(_ id: UUID) -> URL { itemsDir.appendingPathComponent("\(id.uuidString).plist") }
    private func thumbURL(_ id: UUID) -> URL { thumbsDir.appendingPathComponent("\(id.uuidString).png") }

    private func writePayload(_ payload: ClipPayload, id: UUID) {
        let url = payloadURL(id)
        io.async { [weak self] in
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(payload), Self.writePrivate(data, to: url) else {
                // Não foi para o disco: fica na memória nesta sessão e o menu avisa.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if self.items.contains(where: { $0.id == id }) { self.memoryPayloads[id] = payload }
                        self.diskError = true
                    }
                }
                return
            }
        }
    }

    private func saveIndex() {
        // Segredos não entram no índice: nem a prévia mascarada vai para o disco.
        let snapshot = items.filter { !$0.isSecret }
        let pins = items.filter(\.pinned).map(\.id)
        let url = indexURL, pinsURL = pinsURL
        io.async { [weak self] in
            let encoder = JSONEncoder()
            var ok = false
            if let data = try? encoder.encode(snapshot), Self.writePrivate(data, to: url),
               let pinData = try? encoder.encode(pins), Self.writePrivate(pinData, to: pinsURL) {
                ok = true
            }
            if !ok {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.diskError = true } }
            }
        }
    }

    /// Grava de forma atômica e deixa o arquivo legível só pelo dono (0600).
    @discardableResult
    nonisolated private static func writePrivate(_ data: Data, to url: URL) -> Bool {
        do {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    /// Esquece o conteúdo dos itens, na memória e no disco.
    private func deleteFiles(_ ids: [UUID]) {
        for id in ids { memoryPayloads[id] = nil }
        deleteDiskFiles(ids)
    }

    private func deleteDiskFiles(_ ids: [UUID]) {
        for id in ids { thumbCache[id] = nil }
        let urls = ids.flatMap { [payloadURL($0), thumbURL($0)] }
        io.async {
            let fm = FileManager.default
            for url in urls { try? fm.removeItem(at: url) }
        }
    }

    /// Arquivos de versões anteriores ou criados com outra máscara: 0600 nos
    /// arquivos, 0700 nas pastas.
    private func tightenPermissions() {
        for dir in [baseDir, itemsDir, thumbsDir] {
            for file in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                var st = stat()
                guard lstat(file.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_mode & 0o077 != 0 else { continue }
                chmod(file.path, 0o600)
            }
        }
    }

    private func regularFileSize(_ url: URL) -> Int? {
        var st = stat()
        guard lstat(url.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return nil }
        return Int(st.st_size)
    }

    private func load() {
        let data = try? Data(contentsOf: indexURL)
        if let data, let entries = try? JSONDecoder().decode([Lossy<ClipItem>].self, from: data) {
            let valid = entries.compactMap(\.value)
            items = sanitize(valid)
            let changed = valid.count < entries.count || items.count != valid.count
            if valid.count < entries.count {
                // Parte do índice ilegível: os itens que ele não descreve voltam
                // pela reconstrução em vez de serem apagados como órfãos.
                let recovered = rebuildFromPayloads(excluding: Set(items.map(\.id)))
                items = Array((items + recovered).sorted { $0.date > $1.date }.prefix(Self.maxIndexEntries))
            }
            if changed {
                guard let encoded = try? JSONEncoder().encode(items),
                      Self.writePrivate(encoded, to: indexURL) else { return }
            }
        } else {
            let payloads = (try? fm.contentsOfDirectory(at: itemsDir, includingPropertiesForKeys: nil)) ?? []
            guard payloads.contains(where: { $0.pathExtension == "plist" }) else { return }
            // Índice ausente, sem permissão ou danificado, com itens em disco:
            // reconstrói a lista a partir deles e grava o índice novo antes de
            // qualquer limpeza. Se não der para gravar, não apaga nada.
            items = rebuildFromPayloads()
            guard let encoded = try? JSONEncoder().encode(items),
                  Self.writePrivate(encoded, to: indexURL) else { return }
        }
        removeOrphans()
    }

    /// O índice é lido como dado não confiável: ids repetidos saem, tamanhos vêm
    /// do arquivo de verdade e textos longos são cortados.
    private func sanitize(_ saved: [ClipItem]) -> [ClipItem] {
        var seen = Set<UUID>()
        return saved.prefix(Self.maxIndexEntries).compactMap { entry in
            var item = entry
            guard seen.insert(item.id).inserted, let size = regularFileSize(payloadURL(item.id)) else { return nil }
            item.byteSize = size
            item.preview = Pasteboard.previewText(item.preview)
            item.detail = item.detail.map { String($0.prefix(200)) }
            item.sourceApp = item.sourceApp.map { String($0.prefix(100)) }
            item.secretKind = nil
            if let paths = item.filePaths, paths.count > Pasteboard.maxFiles { item.filePaths = Array(paths.prefix(Pasteboard.maxFiles)) }
            return item
        }
    }

    /// Remove o que o app criou e não está mais no índice: só arquivos comuns
    /// com nome de item (<UUID>.plist, <UUID>.png), temporários de gravação e
    /// cópias de índice ilegível de versões anteriores (tinham prévias em texto puro).
    private func removeOrphans() {
        let valid = Set(items.map(\.id))
        for (dir, ext) in [(itemsDir, "plist"), (thumbsDir, "png")] {
            for file in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where regularFileSize(file) != nil {
                if file.lastPathComponent.hasPrefix(".dat.nosync") {
                    try? fm.removeItem(at: file)
                } else if file.pathExtension == ext, let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !valid.contains(id) {
                    try? fm.removeItem(at: file)
                }
            }
        }
        for file in (try? fm.contentsOfDirectory(at: baseDir, includingPropertiesForKeys: nil)) ?? []
        where file.lastPathComponent.hasPrefix("index-ilegivel-") && regularFileSize(file) != nil {
            try? fm.removeItem(at: file)
        }
    }

    /// Recria os metadados lendo cada item salvo. O app de origem se perde; o
    /// alfinete volta pelo pins.json, e o conteúdo volta.
    private func rebuildFromPayloads(excluding known: Set<UUID> = []) -> [ClipItem] {
        let pins = Set((try? JSONDecoder().decode([UUID].self, from: Data(contentsOf: pinsURL))) ?? [])
        let files = (try? fm.contentsOfDirectory(at: itemsDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var rebuilt: [ClipItem] = []
        for file in files where file.pathExtension == "plist" && regularFileSize(file) != nil {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !known.contains(id),
                  let data = try? Data(contentsOf: file),
                  let payload = try? PropertyListDecoder().decode(ClipPayload.self, from: data) else { continue }
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            guard var clip = Pasteboard.classify(payload, id: id, date: date, sourceApp: nil, sourceBundleID: nil) else { continue }
            if let thumb = clip.thumbnail {
                Self.writePrivate(thumb, to: thumbURL(id))
            }
            // Entra como item comum; protectExistingSecrets() decide depois se vai para a memória.
            clip.item.secretKind = nil
            clip.item.pinned = pins.contains(id)
            rebuilt.append(clip.item)
        }
        return Array(rebuilt.sorted { $0.date > $1.date }.prefix(Self.maxIndexEntries))
    }
}
