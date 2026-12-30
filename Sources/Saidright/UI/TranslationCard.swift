import SaidrightCore
import SwiftUI

/// What the translation card shows. The recording itself is an ordinary session.
struct TranslationCardState: Equatable {
    var pair: TranslationPair
    var style: TranslationStyle = .asSaid
    /// The side whose language list is open.
    var picking: TranslationPair.Side?
    var route: TranslationRoute?
    /// A speech model is missing for the spoken language.
    var needsSpeechModel = false
    var shortcut = ""
}

extension TranslationStyle {
    var title: String {
        switch self {
        case .asSaid: tr("translate.style.asSaid")
        case .casual: tr("translate.style.casual")
        case .business: tr("translate.style.business")
        case .prompt: tr("translate.style.prompt")
        }
    }
    /// One line on what comes out.
    var detail: String {
        switch self {
        case .asSaid: tr("translate.style.asSaidDetail")
        case .casual: tr("translate.style.casualDetail")
        case .business: tr("translate.style.businessDetail")
        case .prompt: tr("translate.style.promptDetail")
        }
    }
    var symbol: String {
        switch self {
        case .asSaid: "waveform"
        case .casual: "bubble.left"
        case .business: "briefcase"
        case .prompt: "text.cursor"
        }
    }
}

/// Speak one language, get the text in another: the pair on top, the live voice under it.
struct TranslationCard: View {
    let model: CapsuleModel
    var card: TranslationCardState
    var ink: Bool
    var tint: Color
    var reduceMotion: Bool

    private var primary: Color { ink ? .white.opacity(0.92) : .primary }
    private var secondary: Color { ink ? .white.opacity(0.62) : .secondary }
    private var fill: Color { ink ? .white : .primary }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                side(.from)
                Button { model.onChoosePair?(card.pair.swapped) } label: {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 12, weight: .semibold))
                        .frame(width: 32, height: 32).contentShape(Circle())
                }
                .buttonStyle(.plain).foregroundStyle(primary)
                .accessibilityLabel(tr("translate.swap")).help(tr("translate.swap"))
                side(.to)
            }
            if let picking = card.picking {
                LanguageList(selected: card.pair[picking], fill: fill, primary: primary, secondary: secondary) { choice in
                    model.onChoosePair?(card.pair.choosing(choice, for: picking))
                    model.pickLanguage(nil)
                }
                .transition(.opacity)
            }
            if card.picking == nil { styles.transition(.opacity) }
            status
        }
        .padding(14)
        .frame(width: CapsuleMetrics.cardWidth, alignment: .leading)
        .cardScheme(ink: ink)
    }

    private func side(_ side: TranslationPair.Side) -> some View {
        let open = card.picking == side
        let name = LanguageCatalog.info(card.pair[side])?.nativeName ?? card.pair[side]
        return Button { model.pickLanguage(open ? nil : side) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(side == .from ? tr("translate.from") : tr("translate.to")).font(.system(size: 10.5)).foregroundStyle(secondary)
                HStack(spacing: 4) {
                    Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(primary).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(secondary).rotationEffect(.degrees(open ? 180 : 0))
                }
            }
            .padding(.horizontal, 11).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(fill.opacity(open ? 0.14 : 0.07)))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(side == .from ? tr("translate.from") : tr("translate.to")): \(name)")
        .accessibilityHint(tr("translate.chooseHint"))
    }

    /// How the result is written, one press away while speaking.
    private var styles: some View {
        HStack(spacing: 4) {
            ForEach(TranslationStyle.allCases, id: \.self) { style in
                StyleChip(style: style, selected: style == card.style, fill: fill, primary: primary, secondary: secondary) { model.onChooseStyle?(style) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("translate.style"))
    }

    private struct StyleChip: View {
        var style: TranslationStyle
        var selected: Bool
        var fill: Color
        var primary: Color
        var secondary: Color
        var action: () -> Void
        @State private var hovered = false

        var body: some View {
            Button(action: action) {
                VStack(spacing: 4) {
                    Image(systemName: style.symbol).font(.system(size: 13, weight: .medium)).frame(height: 16)
                    Text(style.title).font(.system(size: 11, weight: selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .foregroundStyle(selected ? primary : secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 7).padding(.horizontal, 4)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill.opacity(selected ? 0.16 : hovered ? 0.08 : 0)))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .help(style.detail)
            .accessibilityLabel(style.title).accessibilityHint(style.detail)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private var status: some View {
        HStack(spacing: 10) {
            CapsuleBars(model: model, tint: tint, reduceMotion: reduceMotion)
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("translate.listening")).font(.system(size: 12.5, weight: .medium)).foregroundStyle(primary)
                if let note { Text(note).font(.system(size: 11)).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 4)
            if card.needsSpeechModel || card.route == .languagesMissing || card.route == .unavailable || card.route == .styleMissing {
                Button(tr("translate.setUp")) { model.onSetUpTranslation?(card.needsSpeechModel) }.buttonStyle(CardButtonStyle(ink: ink, prominent: true))
            } else {
                Button { model.onFinishTranslation?() } label: { Text(card.shortcut.isEmpty ? tr("translate.finish") : "\(tr("translate.finish"))  \(card.shortcut)") }
                    .buttonStyle(CardButtonStyle(ink: ink, prominent: true))
            }
            Button { model.onCancelTranslation?() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 20, height: 24).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(secondary)
                .accessibilityLabel(tr("translate.cancel")).help(tr("translate.cancel"))
        }
    }

    private var note: String? {
        if card.needsSpeechModel { return tr("translate.needsSpeechModel") }
        return switch card.route {
        case .model, .onDevice: tr("translate.onDevice")
        case .provider(let name, true): tr("translate.localProvider", name)
        case .provider(let name, false): tr("translate.cloudProvider", name)
        case .languagesMissing: tr("translate.languagesMissing")
        case .unavailable: tr("translate.unavailable")
        case .styleMissing: tr("translate.style.missing")
        case nil: nil
        }
    }
}

/// The frequent languages first, then every other one.
struct LanguageList: View {
    var selected: String
    var fill: Color
    var primary: Color
    var secondary: Color
    var choose: (String) -> Void
    private let columns = [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            grid(TranslationLanguages.pinned)
            Rectangle().fill(fill.opacity(0.12)).frame(height: 1)
            ScrollView { grid(TranslationLanguages.others) }
                .frame(height: 142)
                .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func grid(_ ids: [String]) -> some View {
        LazyVGrid(columns: columns, spacing: 2) {
            ForEach(ids, id: \.self) { id in
                LanguageRow(name: LanguageCatalog.info(id)?.nativeName ?? id, selected: id == selected, fill: fill, primary: primary) { choose(id) }
            }
        }
    }

    private struct LanguageRow: View {
        var name: String
        var selected: Bool
        var fill: Color
        var primary: Color
        var action: () -> Void
        @State private var hovered = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 6) {
                    Text(name).font(.system(size: 13, weight: selected ? .semibold : .regular)).foregroundStyle(primary).lineLimit(1)
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(primary) }
                }
                .padding(.horizontal, 10).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill.opacity(selected ? 0.14 : hovered ? 0.08 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}
