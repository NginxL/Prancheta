import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// Estado do painel compartilhado entre o controller (teclado) e a view.
@MainActor
final class PanelModel: ObservableObject {
    static let size = NSSize(width: 420, height: 500)

    let store: HistoryStore
    @Published var query = ""
    @Published var pinnedOnly = false
    @Published var selectedID: UUID?
    @Published var focusToken = 0
    @Published var trusted = Accessibility.isTrusted
    /// false quando o painel abriu só para copiar (sem ⌘V no app anterior).
    @Published var pasteAllowed = true

    /// Instante (uptime) em que o painel abriu. Escolher, apagar e limpar logo
    /// depois disso não valem: um ↩ que já vinha sendo digitado em outro app
    /// não pode escolher um item sozinho.
    private var shownAt: TimeInterval = 0
    var armed: Bool { ProcessInfo.processInfo.systemUptime - shownAt >= 0.3 }

    var onPick: ((ClipItem, Bool) -> Void)?
    var onRequestTrust: (() -> Void)?
    var onDelete: ((UUID) -> Void)?

    private var bag: Set<AnyCancellable> = []

    init(store: HistoryStore) {
        self.store = store
        store.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &bag)
        // Ao filtrar ou quando a lista muda, garante que algo válido esteja selecionado.
        Publishers.Merge3(
            $query.map { _ in () },
            $pinnedOnly.map { _ in () },
            store.$items.map { _ in () }
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] in self?.ensureSelection() }
        .store(in: &bag)
    }

    var visible: [ClipItem] {
        var list = store.items
        if pinnedOnly { list = list.filter(\.pinned) }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            list = list.filter {
                $0.preview.range(of: q, options: opts) != nil
                    || ($0.detail?.range(of: q, options: opts) != nil)
                    || ($0.sourceApp?.range(of: q, options: opts) != nil)
            }
        }
        return list
    }

    var willPaste: Bool { pasteAllowed && Settings.shared.autoPaste && trusted }
    var needsTrust: Bool { pasteAllowed && Settings.shared.autoPaste && !trusted }

    func resetForShow(pasteAllowed: Bool) {
        query = ""
        pinnedOnly = false
        trusted = Accessibility.isTrusted
        self.pasteAllowed = pasteAllowed
        shownAt = ProcessInfo.processInfo.systemUptime
        selectedID = visible.first?.id
        focusToken += 1
        objectWillChange.send()
    }

    func ensureSelection() {
        let list = visible
        if let id = selectedID, list.contains(where: { $0.id == id }) { return }
        selectedID = list.first?.id
    }

    func move(_ delta: Int) {
        let list = visible
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == selectedID } ?? -1
        let next = min(max(current + delta, 0), list.count - 1)
        selectedID = list[next].id
    }

    func moveToEdge(last: Bool) {
        selectedID = last ? visible.last?.id : visible.first?.id
    }

    var selectedItem: ClipItem? {
        guard let id = selectedID else { return nil }
        return store.items.first { $0.id == id }
    }

    func pick(_ item: ClipItem, plain: Bool) {
        guard armed else { return }
        onPick?(item, plain)
    }

    func pick(at index: Int) {
        let list = visible
        guard list.indices.contains(index) else { return }
        pick(list[index], plain: false)
    }

    func togglePin(_ item: ClipItem) {
        // Segredos não podem ser fixados (ficam só na memória).
        if !store.togglePin(item.id) { NSSound.beep() }
    }

    func delete(_ item: ClipItem) {
        guard armed else { return }
        // Fixado só sai depois de desafixar: fixar foi para não perder.
        guard !item.pinned else {
            NSSound.beep()
            return
        }
        let list = visible
        if item.id == selectedID, let idx = list.firstIndex(where: { $0.id == item.id }) {
            // Seleciona o vizinho para dar para apagar vários seguidos.
            let neighbor = list.indices.contains(idx + 1) ? list[idx + 1] : (idx > 0 ? list[idx - 1] : nil)
            selectedID = neighbor?.id
        }
        onDelete?(item.id)
        store.remove(item.id)
    }

    func requestTrust() { onRequestTrust?() }
}

/// Painel sem borda que recebe teclado sem ativar o app (como o Spotlight).
/// Assim o app onde a pessoa estava digitando continua em primeiro plano e o
/// ⌘V simulado cai nele.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    let model: PanelModel
    private let panel: KeyablePanel
    private var keyMonitor: Any?
    /// Tecla que escolheu um item e ainda está pressionada: a escolha vale ao
    /// soltar, para a repetição dela não escapar para o app de destino.
    private var pendingPick: (keyCode: UInt16, item: ClipItem, plain: Bool)?
    var onHide: (() -> Void)?
    /// App que estava em primeiro plano quando o painel abriu.
    private(set) var previousApp: NSRunningApplication?
    /// Destino do ⌘V: o app anterior, ou nil quando o painel abriu só para copiar.
    private(set) var pasteTarget: NSRunningApplication?

    var isVisible: Bool { panel.isVisible }

    init(store: HistoryStore) {
        model = PanelModel(store: store)
        panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: PanelModel.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // O painel mostra o que foi copiado: fica fora de capturas e compartilhamento de tela.
        panel.sharingType = .none
        panel.animationBehavior = .utilityWindow
        panel.delegate = self

        let radius: CGFloat = 12
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: PanelModel.size))
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.maskImage = Self.roundedMask(radius: radius)

        let host = NSHostingView(rootView: HistoryView(model: model, cornerRadius: radius))
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        panel.contentView = effect
    }

    // MARK: Mostrar / esconder

    func toggle() {
        panel.isVisible ? hide() : show()
    }

    /// Com `allowPaste` false, o item escolhido só vai para a área de
    /// transferência (usado quando o painel não foi aberto pelo atalho).
    func show(allowPaste: Bool = true) {
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : front
        pasteTarget = allowPaste ? previousApp : nil
        model.resetForShow(pasteAllowed: pasteTarget != nil)
        position()
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.invalidateShadow()
        installKeyMonitor()
    }

    func hide() {
        let wasVisible = panel.isVisible
        removeKeyMonitor()
        pendingPick = nil
        panel.orderOut(nil)
        if wasVisible { onHide?() }
    }

    /// Esconde e devolve o foco ao app anterior, se o Prancheta tiver sido
    /// ativado (por exemplo, quando aberto pelo Dock/Spotlight em vez do atalho).
    func hideAndRestoreFocus() {
        hide()
        if NSApp.isActive {
            NSApp.hide(nil)
            previousApp?.activate()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    // MARK: Posição

    private func position() {
        let size = panel.frame.size
        let gap: CGFloat = 6
        var origin: NSPoint
        var caretTop: CGFloat?

        if let caret = Accessibility.caretRect() {
            origin = NSPoint(x: caret.minX, y: caret.minY - gap - size.height)
            caretTop = caret.maxY
        } else {
            let mouse = NSEvent.mouseLocation
            origin = NSPoint(x: mouse.x + 2, y: mouse.y - gap - size.height)
            caretTop = mouse.y
        }

        let anchor = NSPoint(x: origin.x, y: origin.y + size.height)
        let screen = NSScreen.screens.first { NSMouseInRect(anchor, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            panel.center()
            return
        }
        // Sem espaço embaixo: abre acima do cursor.
        if origin.y < visible.minY, let top = caretTop, top + gap + size.height <= visible.maxY {
            origin.y = top + gap
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(origin)
    }

    // MARK: Teclado

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            // O monitor local sempre roda na main thread.
            nonisolated(unsafe) let keyEvent = event
            let consumed = MainActor.assumeIsolated { self.handle(keyEvent) == nil }
            return consumed ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard panel.isKeyWindow else { return event }
        if event.type == .keyUp {
            guard let pending = pendingPick, pending.keyCode == event.keyCode else { return event }
            pendingPick = nil
            model.pick(pending.item, plain: pending.plain)
            return nil
        }
        // Enquanto a tecla da escolha estiver pressionada, nada mais vale.
        if pendingPick != nil { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        switch Int(event.keyCode) {
        case kVK_DownArrow:
            model.move(+1); return nil
        case kVK_UpArrow:
            model.move(-1); return nil
        case kVK_PageDown:
            model.move(+6); return nil
        case kVK_PageUp:
            model.move(-6); return nil
        case kVK_Home:
            model.moveToEdge(last: false); return nil
        case kVK_End:
            model.moveToEdge(last: true); return nil
        case kVK_Return, kVK_ANSI_KeypadEnter:
            // ↩ segurado (repetição) não escolhe item; a escolha vale ao soltar.
            if !event.isARepeat, model.armed, let item = model.selectedItem {
                pendingPick = (event.keyCode, item, flags.contains(.shift))
            }
            return nil
        case kVK_Escape:
            if model.query.isEmpty { hideAndRestoreFocus() } else { model.query = "" }
            return nil
        case kVK_Tab:
            model.pinnedOnly.toggle(); return nil
        default:
            break
        }

        guard flags.contains(.command) else { return event }
        if event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
            // Com texto na busca, ⌘⌫ faz o de sempre no campo (apaga a linha digitada).
            guard model.query.isEmpty else { return event }
            if let item = model.selectedItem { model.delete(item) }
            return nil
        }
        switch chars {
        case "p":
            if let item = model.selectedItem { model.togglePin(item) }
            return nil
        case "w":
            hideAndRestoreFocus(); return nil
        case "1", "2", "3", "4", "5", "6", "7", "8", "9":
            let list = model.visible
            let index = Int(chars)! - 1
            if !event.isARepeat, model.armed, list.indices.contains(index) {
                pendingPick = (event.keyCode, list[index], false)
            }
            return nil
        default:
            return event
        }
    }

    // MARK: Utilitários

    #if DEBUG
    func snapshot(to url: URL) {
        guard let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
    #endif

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
