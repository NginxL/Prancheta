// Gera o ícone do app (PNG 1024x1024). Uso: swift scripts/make-icon.swift saida.png
// Desenhado só com formas, sem símbolos do sistema, para o ícone poder ser
// distribuído junto com o código sob a licença do projeto.
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let side = 1024

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { exit(1) }
rep.size = NSSize(width: side, height: side)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

func withShadow(_ alpha: CGFloat, blur: CGFloat, offset: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(alpha)
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: -offset)
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

// Grade padrão de ícone do macOS: 824 de conteúdo em 1024, cantos de ~185.
let inset: CGFloat = 100
let shape = rounded(inset, inset, CGFloat(side) - inset * 2, CGFloat(side) - inset * 2, 185)
withShadow(0.28, blur: 28, offset: 10) {
    NSColor.black.setFill()
    shape.fill()
}
NSGradient(
    starting: NSColor(srgbRed: 0.36, green: 0.55, blue: 1.00, alpha: 1),
    ending: NSColor(srgbRed: 0.24, green: 0.25, blue: 0.78, alpha: 1)
)!.draw(in: shape, angle: -90)

// Folha de trás: o histórico.
withShadow(0.18, blur: 18, offset: 6) {
    NSColor.white.withAlphaComponent(0.55).setFill()
    rounded(372, 210, 380, 520, 44).fill()
}

// Prancheta da frente.
let board = rounded(272, 250, 400, 540, 48)
withShadow(0.25, blur: 22, offset: 8) {
    NSColor.white.setFill()
    board.fill()
}

// Linhas de texto.
NSColor(srgbRed: 0.72, green: 0.78, blue: 0.95, alpha: 1).setFill()
for (i, width) in [260.0, 300.0, 220.0, 280.0, 180.0].enumerated() {
    rounded(342, 610 - CGFloat(i) * 68, CGFloat(width), 30, 15).fill()
}

// Presilha no topo.
let clip = rounded(382, 742, 180, 96, 30)
withShadow(0.25, blur: 10, offset: 4) {
    NSColor(srgbRed: 0.16, green: 0.20, blue: 0.45, alpha: 1).setFill()
    clip.fill()
}
NSColor(srgbRed: 0.36, green: 0.55, blue: 1.00, alpha: 1).setFill()
rounded(442, 800, 60, 22, 11).fill()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: output))
print("ícone gerado em \(output)")
