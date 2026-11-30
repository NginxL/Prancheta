import AppKit

/// Observa a área de transferência do sistema. O macOS não avisa quando ela
/// muda, então o jeito é conferir o `changeCount` a cada fração de segundo
/// (custo desprezível: é só a leitura de um inteiro).
@MainActor
final class ClipboardMonitor {
    var onCapture: ((CapturedClip) -> Void)?

    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var observers: [NSObjectProtocol] = []

    /// Leitura dos dados, detector de segredos e miniatura rodam fora da thread
    /// principal, numa fila serial para os itens entrarem na ordem em que foram
    /// copiados. Um app que demora para entregar o dado prende só essa fila.
    private let work = DispatchQueue(label: "prancheta.captura", qos: .userInitiated)

    /// Último instante (uptime) em que um gerenciador de senhas estava em
    /// primeiro plano. A cópia só é lida no ciclo seguinte, até 0.5s depois, e
    /// nesse meio tempo a pessoa pode já ter trocado de app: o que for copiado
    /// até `passwordAppGrace` depois de sair de um gerenciador fica de fora.
    private var passwordAppSeenAt: TimeInterval = -.infinity
    private static let passwordAppGrace: TimeInterval = 1.5

    /// Limite de ritmo: até 15 capturas seguidas, repondo 1 por segundo. Ao
    /// estourar, para de capturar até a área de transferência ficar 3s sem
    /// mudar. Um app que grava nela sem parar não empurra o histórico inteiro
    /// para fora nem regrava o disco sem freio.
    private var tokens = 15.0
    private var refilledAt = ProcessInfo.processInfo.systemUptime
    private var lastChangeAt = -TimeInterval.infinity
    private var throttled = false
    private static let bucketSize = 15.0
    private static let refillPerSecond = 1.0
    private static let quietToResume: TimeInterval = 3
    /// Última vez que uma cópia ficou de fora pelo limite de ritmo (para o menu).
    private(set) var throttledAt: TimeInterval = -.infinity

    /// macOS 15.4 ou mais novo com a leitura da área de transferência negada ao app.
    var accessDenied: Bool {
        if #available(macOS 15.4, *) { return NSPasteboard.general.accessBehavior == .alwaysDeny }
        return false
    }

    var recentlyThrottled: Bool { ProcessInfo.processInfo.systemUptime - throttledAt < 30 }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard Pasteboard.isPasswordApp(app?.bundleIdentifier) else { return }
                MainActor.assumeIsolated { self?.passwordAppSeenAt = ProcessInfo.processInfo.systemUptime }
            })
        }
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Ignora a mudança feita pelo próprio app (o changeCount da escrita dele).
    func skip(_ changeCount: Int) {
        lastChangeCount = max(lastChangeCount, changeCount)
    }

    private func poll() {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        guard !Settings.shared.paused, !accessDenied else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let source = NSWorkspace.shared.frontmostApplication
        if Pasteboard.isPasswordApp(source?.bundleIdentifier) { passwordAppSeenAt = now }
        guard now - passwordAppSeenAt > Self.passwordAppGrace else { return }

        let quiet = now - lastChangeAt
        lastChangeAt = now
        if throttled {
            guard quiet >= Self.quietToResume else {
                throttledAt = now
                return
            }
            throttled = false
            tokens = Self.bucketSize
        }
        tokens = min(Self.bucketSize, tokens + (now - refilledAt) * Self.refillPerSecond)
        refilledAt = now
        guard tokens >= 1 else {
            throttled = true
            throttledAt = now
            return
        }
        tokens -= 1

        let allowRemote = Settings.shared.captureRemote
        let date = Date()
        let name = Pasteboard.cleanName(source?.localizedName)
        let bundleID = source?.bundleIdentifier
        work.async { [weak self] in
            guard let raw = Pasteboard.readPayload(NSPasteboard.general, expecting: count, allowRemote: allowRemote) else { return }
            // Quando o app declara quem copiou, isso vale mais do que o app da frente.
            var sourceName = name, sourceID = bundleID
            if let declared = raw.declaredSource, declared != bundleID,
               let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: declared) {
                sourceID = declared
                sourceName = Pasteboard.cleanName(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
            }
            guard let clip = Pasteboard.classify(raw.payload, id: UUID(), date: date, sourceApp: sourceName, sourceBundleID: sourceID) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onCapture?(clip) }
            }
        }
    }
}
