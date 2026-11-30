import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @ObservedObject var model: PanelModel
    let cornerRadius: CGFloat
    @FocusState private var searchFocused: Bool

    var body: some View {
        let visible = model.visible
        VStack(spacing: 0) {
            header
            searchBar
            Divider().opacity(0.5)
            if visible.isEmpty {
                emptyState
            } else {
                list(visible)
            }
            footer
        }
        .frame(width: PanelModel.size.width, height: PanelModel.size.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onAppear { searchFocused = true }
        .onChange(of: model.focusToken) { searchFocused = true }
    }

    // MARK: Partes

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.on.clipboard")
                .foregroundStyle(.secondary)
            Text("Área de transferência")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Picker("", selection: $model.pinnedOnly) {
                Text("Todos").tag(false)
                Text("Fixados").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 130)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 9)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Buscar no histórico", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($searchFocused)
            if !model.query.isEmpty {
                Button {
                    model.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private func list(_ visible: [ClipItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                        ClipRow(
                            item: item,
                            index: index,
                            isSelected: item.id == model.selectedID,
                            model: model
                        )
                        .id(item.id)
                        .onTapGesture { model.pick(item, plain: false) }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .onChange(of: model.selectedID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: model.query.isEmpty ? (model.pinnedOnly ? "pin" : "doc.on.clipboard") : "magnifyingglass")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
            Text(emptyTitle)
                .font(.system(size: 13, weight: .medium))
            Text(emptySubtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity)
    }

    private var emptyTitle: String {
        if !model.query.isEmpty { return String(localized: "Nada encontrado") }
        return model.pinnedOnly ? String(localized: "Nenhum item fixado") : String(localized: "Nada copiado ainda")
    }

    private var emptySubtitle: String {
        if !model.query.isEmpty { return String(localized: "Nenhum item do histórico tem \"\(model.query)\".") }
        return model.pinnedOnly
            ? String(localized: "Use ⌘P ou o alfinete para manter um item, ele não sai nem com Limpar histórico.")
            : String(localized: "Copie um texto, imagem ou arquivo e ele aparece aqui.")
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.5)
            if model.needsTrust {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text("Sem Acessibilidade, o item só vai para a área de transferência.")
                        .font(.system(size: 11))
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button("Permitir") { model.requestTrust() }
                        .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                Divider().opacity(0.5)
            }
            HStack(spacing: 12) {
                hint("↩", model.willPaste ? String(localized: "colar") : String(localized: "copiar"))
                hint("⇧↩", String(localized: "texto puro"))
                hint("⌘P", String(localized: "fixar"))
                hint("⌘⌫", String(localized: "apagar"))
                hint("⇥", String(localized: "fixados"))
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        }
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 3) {
            Text(key).font(.system(size: 10.5, weight: .semibold))
            Text(label).font(.system(size: 10.5))
        }
        .foregroundStyle(.secondary)
    }
}

// MARK: Linha

struct ClipRow: View {
    let item: ClipItem
    let index: Int
    let isSelected: Bool
    @ObservedObject var model: PanelModel
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            leading
            VStack(alignment: .leading, spacing: 3) {
                Text(displayText)
                    .font(.system(size: 12.5))
                    .lineLimit(item.kind == .text ? 3 : 2)
                    .truncationMode(.tail)
                    .foregroundStyle(item.kind == .link ? Color.accentColor : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(metaLine)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            trailing
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.22) : (hovering ? Color.primary.opacity(0.06) : .clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var leading: some View {
        switch item.kind {
        case .image:
            if let thumb = model.store.thumbnail(for: item.id) {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .padding(4)
                    .frame(width: 96, height: 64)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
            } else {
                symbol("photo")
            }
        case .files:
            Image(nsImage: Icons.file(item.filePaths?.first))
                .resizable()
                .frame(width: 30, height: 30)
                .frame(width: 30)
        case .text, .link:
            if item.isSecret {
                symbol("key.fill")
            } else if let icon = Icons.app(item.sourceBundleID) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 26, height: 26)
                    .frame(width: 30)
            } else {
                symbol(item.kind == .link ? "link" : "text.alignleft")
            }
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .frame(width: 30, height: 30)
    }

    private var trailing: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
            HStack(spacing: 7) {
                if (hovering || item.pinned) && !item.isSecret {
                    Button {
                        model.togglePin(item)
                    } label: {
                        Image(systemName: item.pinned ? "pin.fill" : "pin")
                            .foregroundStyle(item.pinned ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(item.pinned ? String(localized: "Desafixar (⌘P)") : String(localized: "Fixar (⌘P)"))
                }
                if hovering {
                    Button {
                        model.delete(item)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(item.pinned ? String(localized: "Desafixe para apagar") : String(localized: "Apagar (⌘⌫)"))
                }
            }
            .font(.system(size: 11))
        }
        .frame(minWidth: 28, alignment: .trailing)
    }

    private var displayText: String {
        switch item.kind {
        case .image:
            return String(localized: "Imagem")
        case .files:
            return PreviewText.visible(item.preview, limit: 400)
        case .text, .link:
            let shown = PreviewText.visible(item.preview.trimmingCharacters(in: .whitespacesAndNewlines), limit: 400)
            return shown.isEmpty ? String(localized: "(espaços em branco)") : shown
        }
    }

    private var metaLine: String {
        var parts: [String] = []
        if let app = item.sourceApp { parts.append(app) }
        if let detail = item.detail { parts.append(detail) }
        if item.hasRichText { parts.append(String(localized: "com formatação")) }
        parts.append(RelativeTime.string(for: item.date))
        return parts.joined(separator: " · ")
    }
}

// MARK: Apoio

/// Texto da prévia como ele é: caracteres invisíveis, de controle e de direção
/// (que fazem um texto parecer outro) aparecem marcados, e sequências longas de
/// espaços viram "⋯" para o resto do texto não sumir da linha.
enum PreviewText {
    private static let invisible: Set<UInt32> = Set(0x200B...0x200F).union(0x202A...0x202E).union(0x2066...0x2069).union([0xFEFF, 0x00AD, 0x2060])

    static func visible(_ text: String, limit: Int) -> String {
        var out = String.UnicodeScalarView()
        var spaces = 0
        var count = 0
        for u in text.unicodeScalars.prefix(limit * 4) {
            if count >= limit { out.append("…"); break }
            if u == " " || u == "\t" {
                spaces += 1
                if spaces <= 8 { out.append(u); count += 1 } else if spaces == 9 { out.append(contentsOf: " ⋯ ".unicodeScalars) }
                continue
            }
            spaces = 0
            let isBreak = u == "\n" || u == "\r"
            if invisible.contains(u.value) || (u.properties.generalCategory == .control && !isBreak) {
                out.append(contentsOf: "⟨U+\(String(u.value, radix: 16, uppercase: true))⟩".unicodeScalars)
            } else {
                out.append(u)
            }
            count += 1
        }
        return String(out)
    }
}

@MainActor
enum Icons {
    private static var appCache: [String: NSImage] = [:]

    static func app(_ bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let cached = appCache[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        appCache[bundleID] = icon
        return icon
    }

    private static var typeCache: [String: NSImage] = [:]

    /// Ícone pela extensão, sem acessar o caminho: um caminho vindo da área de
    /// transferência pode apontar para um volume de rede lento ou fora do ar e
    /// travar o painel. Sem extensão, mostra pasta (o caso mais comum).
    static func file(_ path: String?) -> NSImage {
        let ext = (path.map { ($0 as NSString).pathExtension } ?? "").lowercased()
        if let cached = typeCache[ext] { return cached }
        let type: UTType = ext.isEmpty ? .folder : (UTType(filenameExtension: ext) ?? .data)
        let icon = NSWorkspace.shared.icon(for: type)
        typeCache[ext] = icon
        return icon
    }
}

enum RelativeTime {
    private static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        // Mesmo idioma da interface do app (não necessariamente o da região).
        f.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "pt-BR")
        f.unitsStyle = .short
        return f
    }()

    static func string(for date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return String(localized: "agora") }
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
