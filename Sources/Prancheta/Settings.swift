import AppKit
import Carbon.HIToolbox

/// Combinações de teclas oferecidas para abrir o histórico. A tecla é a que
/// produz "V" no layout de teclado atual (ver KeyboardLayout).
struct HotKeyOption {
    let title: String
    let modifiers: UInt32

    static let all: [HotKeyOption] = [
        HotKeyOption(title: "⇧⌘V", modifiers: UInt32(cmdKey | shiftKey)),
        HotKeyOption(title: "⌥⌘V", modifiers: UInt32(cmdKey | optionKey)),
        HotKeyOption(title: "⌃⌘V", modifiers: UInt32(cmdKey | controlKey)),
        HotKeyOption(title: "⌃⌥V", modifiers: UInt32(controlKey | optionKey)),
    ]
}

/// Preferências do app, persistidas no UserDefaults.
@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()

    static let limitOptions = [25, 50, 100, 200]

    private let defaults = UserDefaults.standard

    @Published var autoPaste: Bool {
        didSet { defaults.set(autoPaste, forKey: "autoPaste") }
    }
    @Published var paused: Bool {
        didSet { defaults.set(paused, forKey: "paused") }
    }
    @Published var maxItems: Int {
        didSet { defaults.set(maxItems, forKey: "maxItems") }
    }
    @Published var hotKeyIndex: Int {
        didSet { defaults.set(hotKeyIndex, forKey: "hotKeyIndex") }
    }
    /// Segredos reconhecidos ficam só na memória e aparecem mascarados.
    @Published var protectSecrets: Bool {
        didSet { defaults.set(protectSecrets, forKey: "protectSecrets") }
    }
    /// Guarda o que chega de outros aparelhos pelo Universal Clipboard.
    @Published var captureRemote: Bool {
        didSet { defaults.set(captureRemote, forKey: "captureRemote") }
    }

    var askedForTrust: Bool {
        get { Self.saved()["askedForTrust"] as? Bool ?? false }
        set { defaults.set(newValue, forKey: "askedForTrust") }
    }

    var hotKey: HotKeyOption {
        HotKeyOption.all[min(max(hotKeyIndex, 0), HotKeyOption.all.count - 1)]
    }

    /// Lê só o que o próprio app gravou. O UserDefaults também aceita valores
    /// passados na linha de comando (`-protectSecrets NO`), e quem abrisse o
    /// app assim desligaria a proteção sem passar pelo menu.
    private static func saved() -> [String: Any] {
        let domain = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        return UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
    }

    private init() {
        let saved = Self.saved()
        autoPaste = saved["autoPaste"] as? Bool ?? true
        protectSecrets = saved["protectSecrets"] as? Bool ?? true
        captureRemote = saved["captureRemote"] as? Bool ?? false
        paused = saved["paused"] as? Bool ?? false
        // Valores fora das opções (ex.: editados à mão com `defaults`) voltam ao padrão;
        // um limite 0 apagaria todo o histórico não fixado.
        let storedMax = saved["maxItems"] as? Int ?? 50
        maxItems = Settings.limitOptions.contains(storedMax) ? storedMax : 50
        let storedHotKey = saved["hotKeyIndex"] as? Int ?? 0
        hotKeyIndex = HotKeyOption.all.indices.contains(storedHotKey) ? storedHotKey : 0
    }
}
