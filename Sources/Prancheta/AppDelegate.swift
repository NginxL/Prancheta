import AppKit
import Security
import ServiceManagement

@main
@MainActor
enum PranchetaMain {
    /// Mantém viva a fonte do sinal de encerramento.
    private static var termination: DispatchSourceSignal?

    static func main() {
        // Tudo que o processo criar (pastas, temporários, itens) já nasce só para o dono.
        umask(0o077)
        // pkill e SIGTERM encerram pelo caminho normal, que espera as gravações
        // pendentes e tira da área de transferência o segredo colado.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        termination = source

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// Confere o lacre do próprio bundle: arquivo plantado dentro do app ou
/// Info.plist trocado depois da assinatura invalidam a verificação.
enum CodeIntegrity {
    static func check() -> Bool {
        #if DEBUG
        return true
        #else
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
        #endif
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings.shared
    private let store = HistoryStore()
    private let monitor = ClipboardMonitor()
    private lazy var panel = PanelController(store: store)
    private var hotKey: HotKey!
    private var statusItem: NSStatusItem!
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var housekeeping: Timer?

    /// Capturas que chegam com o painel aberto entram quando ele fecha, para a
    /// lista não andar embaixo do clique ou do ⌘1 a ⌘9.
    private var pendingCaptures: [CapturedClip] = []
    /// Segredo devolvido à área de transferência: sai dela depois de
    /// `secretPasteboardLifetime`, ao bloquear a tela e ao sair do app.
    private var secretOnPasteboard: (count: Int, id: UUID)?
    private var secretWipe: DispatchWorkItem?
    /// Assinatura do próprio app conferida na abertura. Sem ela, não cola sozinho.
    private var codeIntact = true

    /// Segredos ficam no histórico por este tempo, e somem antes disso ao
    /// bloquear a tela ou pôr o Mac para dormir.
    static let secretLifetime: TimeInterval = 15 * 60
    static let secretPasteboardLifetime: TimeInterval = 60

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let problem = store.startupError {
            let alert = NSAlert()
            alert.messageText = String(localized: "O Prancheta não pode abrir")
            alert.informativeText = problem
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        guard store.ownsLock else {
            // Outra instância já está rodando com a mesma pasta de dados.
            NSApp.terminate(nil)
            return
        }
        codeIntact = CodeIntegrity.check()

        monitor.onCapture = { [weak self] clip in self?.receive(clip) }
        monitor.start()

        panel.model.onPick = { [weak self] item, plain in self?.pick(item, plain: plain) }
        panel.model.onRequestTrust = { [weak self] in self?.askForTrust() }
        panel.model.onDelete = { [weak self] id in self?.wipeSecretFromPasteboard(only: id) }
        panel.onHide = { [weak self] in self?.flushPendingCaptures() }

        hotKey = HotKey { [weak self] in self?.panel.toggle() }
        applyHotKey(showErrors: false)
        observeSystem()
        housekeeping = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.store.purgeSecrets(olderThan: Self.secretLifetime) }
        }

        setupStatusItem()

        if !codeIntact {
            let alert = NSAlert()
            alert.messageText = String(localized: "A assinatura do Prancheta não confere")
            alert.informativeText = String(localized: "Algum arquivo dentro do app foi alterado depois da assinatura. Colar sozinho fica desligado até você reinstalar o app.")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        } else if settings.autoPaste && !Accessibility.isTrusted && !settings.askedForTrust {
            settings.askedForTrust = true
            Accessibility.requestTrust()
        }
        #if DEBUG
        // Só em build de depuração. Prévia do painel em PNG, para conferir o layout:
        //   Prancheta --snapshot /caminho/saida.png [--dark] [--wait segundos]
        // Com --wait, o app fica capturando a área de transferência antes da prévia
        // (útil para ver itens que só existem na memória, como segredos).
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--show") {
            panel.show()
        }
        if let i = args.firstIndex(of: "--snapshot"), args.indices.contains(i + 1) {
            NSApp.appearance = NSAppearance(named: args.contains("--dark") ? .darkAqua : .aqua)
            let wait = args.firstIndex(of: "--wait").flatMap { args.indices.contains($0 + 1) ? Double(args[$0 + 1]) : nil } ?? 0
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                self.panel.show()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    self.panel.snapshot(to: URL(fileURLWithPath: args[i + 1]))
                    NSApp.terminate(nil)
                }
            }
        }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        wipeSecretFromPasteboard()
        store.flush()
    }

    /// Abrir o app de novo (Spotlight, Launchpad, Finder) mostra o histórico,
    /// só para copiar: o ⌘V automático fica para o atalho. Esses caminhos
    /// ativam o app; um `open -g` de outro processo não ativa, e aí o painel
    /// não abre (senão qualquer processo abriria o painel com o teclado preso
    /// nele e a colagem armada no app em uso).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard NSApp.isActive, !self.panel.isVisible else { return }
            self.panel.show(allowPaste: false)
        }
        return false
    }

    // MARK: Sistema

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let lockdown: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.lockdown() } }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            observers.append((workspace, workspace.addObserver(forName: name, object: nil, queue: .main, using: lockdown)))
        }
        observers.append((distributed, distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main, using: lockdown)))
        // O atalho segue a tecla que produz "V" quando o layout de teclado muda.
        let layoutChanged = Notification.Name("com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged")
        observers.append((distributed, distributed.addObserver(forName: layoutChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyHotKey(showErrors: false) }
        }))
    }

    /// Tela bloqueada, Mac dormindo ou troca de usuário: segredos somem do
    /// histórico e da área de transferência.
    private func lockdown() {
        panel.hide()
        wipeSecretFromPasteboard()
        store.purgeSecrets()
    }

    // MARK: Captura

    private func receive(_ clip: CapturedClip) {
        if panel.isVisible {
            if pendingCaptures.count < 50 { pendingCaptures.append(clip) }
        } else {
            store.add(clip)
        }
    }

    private func flushPendingCaptures() {
        let pending = pendingCaptures
        pendingCaptures = []
        for clip in pending { store.add(clip) }
    }

    // MARK: Escolha de item

    private func pick(_ item: ClipItem, plain: Bool) {
        guard let payload = store.payload(for: item.id) else {
            NSSound.beep()
            // Conteúdo ilegível ou alterado fora do app: some da lista, a menos que seja fixado.
            if !item.pinned { store.remove(item.id) }
            return
        }
        guard let written = Pasteboard.write(payload, item: item, plain: plain) else {
            NSSound.beep()
            return
        }
        monitor.skip(written)
        if item.isSecret { armSecretWipe(count: written, id: item.id) }
        store.touch(item.id)

        let target = panel.pasteTarget
        let shouldPaste = settings.autoPaste && Accessibility.isTrusted && codeIntact && target != nil
        panel.hideAndRestoreFocus()
        if shouldPaste, let target {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                self.pasteWhenReady(into: target, expecting: written, attempt: 0)
            }
        }
    }

    /// Só envia o ⌘V quando: o foco voltou para o app onde o painel foi aberto
    /// (e o elemento com foco de teclado é dele), o painel está fechado, a área
    /// de transferência ainda tem o que o Prancheta gravou e nenhuma tecla
    /// modificadora está pressionada (senão um Shift ainda segurado do ⇧↩
    /// viraria ⇧⌘V). Espera até 1s; se não der, o item fica só na área de transferência.
    private func pasteWhenReady(into target: NSRunningApplication, expecting changeCount: Int, attempt: Int) {
        guard NSPasteboard.general.changeCount == changeCount else {
            NSSound.beep()
            return
        }
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier
        let modifiersHeld = !NSEvent.modifierFlags.intersection([.shift, .option, .control, .command]).isEmpty
        var ready = frontmost && !modifiersHeld && !panel.isVisible
        if ready, let focusPID = Accessibility.focusedElementPID() {
            ready = focusPID == target.processIdentifier
        }
        if ready {
            Accessibility.sendPaste()
        } else if attempt < 50 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                self.pasteWhenReady(into: target, expecting: changeCount, attempt: attempt + 1)
            }
        } else {
            NSSound.beep()
        }
    }

    private func armSecretWipe(count: Int, id: UUID) {
        secretWipe?.cancel()
        secretOnPasteboard = (count, id)
        let work = DispatchWorkItem { [weak self] in self?.wipeSecretFromPasteboard() }
        secretWipe = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.secretPasteboardLifetime, execute: work)
    }

    /// Tira da área de transferência o segredo que o Prancheta colocou lá, se
    /// ninguém copiou outra coisa depois. Com `only`, só se for aquele item.
    private func wipeSecretFromPasteboard(only id: UUID? = nil) {
        guard let secret = secretOnPasteboard, id == nil || id == secret.id else { return }
        secretOnPasteboard = nil
        secretWipe?.cancel()
        secretWipe = nil
        let pb = NSPasteboard.general
        if pb.changeCount == secret.count {
            monitor.skip(pb.clearContents())
        }
    }

    private func askForTrust() {
        panel.hide()
        Accessibility.requestTrust()
        Accessibility.openSettings()
    }

    // MARK: Atalho

    private func applyHotKey(showErrors: Bool) {
        let option = settings.hotKey
        if !hotKey.register(option), showErrors {
            let alert = NSAlert()
            alert.messageText = String(localized: "Não deu para usar \(option.title)")
            alert.informativeText = String(localized: "Outro app já registrou essa combinação. Escolha outro atalho no menu do Prancheta.")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    // MARK: Menu da barra

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Prancheta")
            image?.isTemplate = true
            button.image = image
            button.appearsDisabled = settings.paused
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        addItem(menu, String(localized: "Abrir histórico (\(settings.hotKey.title))"), #selector(openPanel))
        let count = store.items.count
        addNote(menu, count == 1 ? String(localized: "1 item guardado") : String(localized: "\(count) itens guardados"))
        if !codeIntact { addNote(menu, String(localized: "⚠︎ Assinatura do app não confere: colar sozinho desligado")) }
        if store.diskError { addNote(menu, String(localized: "⚠︎ Falha ao gravar no disco: parte do histórico só na memória")) }
        if monitor.accessDenied { addNote(menu, String(localized: "⚠︎ Acesso à área de transferência negado nos Ajustes")) }
        if monitor.recentlyThrottled { addNote(menu, String(localized: "⚠︎ Cópias demais em sequência: algumas ficaram de fora")) }
        menu.addItem(.separator())

        addItem(menu, String(localized: "Colar automaticamente ao escolher"), #selector(toggleAutoPaste)).state = settings.autoPaste ? .on : .off
        addItem(menu, String(localized: "Pausar captura"), #selector(togglePause)).state = settings.paused ? .on : .off
        addItem(menu, String(localized: "Não gravar segredos em disco"), #selector(toggleProtectSecrets)).state =
            settings.protectSecrets ? .on : .off
        addItem(menu, String(localized: "Guardar o que vem de outros aparelhos"), #selector(toggleCaptureRemote)).state =
            settings.captureRemote ? .on : .off

        let hotKeyMenu = NSMenu()
        for (index, option) in HotKeyOption.all.enumerated() {
            let item = addItem(hotKeyMenu, option.title, #selector(chooseHotKey(_:)))
            item.tag = index
            item.state = index == settings.hotKeyIndex ? .on : .off
        }
        let hotKeyItem = NSMenuItem(title: String(localized: "Atalho"), action: nil, keyEquivalent: "")
        hotKeyItem.submenu = hotKeyMenu
        menu.addItem(hotKeyItem)

        let limitMenu = NSMenu()
        for limit in Settings.limitOptions {
            let item = addItem(limitMenu, String(localized: "\(limit) itens"), #selector(chooseLimit(_:)))
            item.tag = limit
            item.state = limit == settings.maxItems ? .on : .off
        }
        let limitItem = NSMenuItem(title: String(localized: "Guardar até"), action: nil, keyEquivalent: "")
        limitItem.submenu = limitMenu
        menu.addItem(limitItem)

        addItem(menu, String(localized: "Abrir ao iniciar sessão"), #selector(toggleLaunchAtLogin)).state =
            SMAppService.mainApp.status == .enabled ? .on : .off

        menu.addItem(.separator())
        if !Accessibility.isTrusted {
            addItem(menu, String(localized: "Permitir colar automaticamente…"), #selector(requestTrustFromMenu))
        }
        addItem(menu, String(localized: "Limpar histórico (mantém fixados)…"), #selector(clearHistory))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Sair do Prancheta"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @discardableResult
    private func addItem(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    private func addNote(_ menu: NSMenu, _ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    /// Pergunta antes de uma ação que apaga ou expõe dados. true: seguir.
    private func confirm(_ title: String, _ text: String, action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: String(localized: "Cancelar"))
        alert.addButton(withTitle: action).hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    @objc private func openPanel() {
        // Espera o menu fechar antes de abrir o painel.
        DispatchQueue.main.async { self.panel.show() }
    }

    @objc private func toggleAutoPaste() {
        settings.autoPaste.toggle()
        if settings.autoPaste && !Accessibility.isTrusted {
            askForTrust()
        }
    }

    @objc private func togglePause() {
        settings.paused.toggle()
        statusItem.button?.appearsDisabled = settings.paused
    }

    @objc private func toggleProtectSecrets() {
        if settings.protectSecrets {
            guard confirm(
                String(localized: "Gravar segredos em disco?"),
                String(localized: "Tokens, chaves e senhas copiados daqui em diante passam a ficar em texto puro no histórico, até saírem pelo limite."),
                action: String(localized: "Desligar proteção")
            ) else { return }
        }
        settings.protectSecrets.toggle()
        // Ao ligar, o que já estava gravado e parece segredo sai do disco.
        store.protectExistingSecrets()
    }

    @objc private func toggleCaptureRemote() {
        settings.captureRemote.toggle()
    }

    @objc private func chooseHotKey(_ sender: NSMenuItem) {
        settings.hotKeyIndex = sender.tag
        applyHotKey(showErrors: true)
    }

    @objc private func chooseLimit(_ sender: NSMenuItem) {
        let dropped = store.unpinnedCount - sender.tag
        if dropped > 0 {
            guard confirm(
                String(localized: "Guardar só \(sender.tag) itens?"),
                dropped == 1 ? String(localized: "O item mais antigo sai do histórico agora.") : String(localized: "Os \(dropped) itens mais antigos saem do histórico agora."),
                action: String(localized: "Apagar e reduzir")
            ) else { return }
        }
        settings.maxItems = sender.tag
        store.applyLimit()
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = String(localized: "Não deu para alterar a abertura automática")
            alert.informativeText = error.localizedDescription + "\n\n" + String(localized: "Dá para fazer manualmente em Ajustes do Sistema > Geral > Itens de Início.")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func requestTrustFromMenu() {
        askForTrust()
    }

    @objc private func clearHistory() {
        let count = store.unpinnedCount
        guard count > 0 else { return }
        guard confirm(
            String(localized: "Limpar o histórico?"),
            count == 1 ? String(localized: "1 item sai do histórico. Os fixados ficam.") : String(localized: "\(count) itens saem do histórico. Os fixados ficam."),
            action: String(localized: "Limpar")
        ) else { return }
        wipeSecretFromPasteboard()
        store.clearUnpinned()
    }
}
