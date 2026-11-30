import AppKit
import Carbon.HIToolbox

/// Atalho global via Carbon (RegisterEventHotKey). Funciona com o app em
/// segundo plano e não precisa da permissão de Acessibilidade.
@MainActor
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
                MainActor.assumeIsolated { hotKey.action() }
                return noErr
            },
            1, &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
    }

    /// Registra a combinação. Devolve false se outro app já usa a mesma.
    @discardableResult
    func register(_ option: HotKeyOption) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: OSType(0x5052_4E43), id: 1) // 'PRNC'
        let keyCode = UInt32(KeyboardLayout.keyCode(producing: "v"))
        let status = RegisterEventHotKey(keyCode, option.modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        return status == noErr
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}
