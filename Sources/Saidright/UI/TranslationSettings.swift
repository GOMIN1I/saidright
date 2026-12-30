import SaidrightCore
import SwiftUI

/// Settings → Translation: the pair, the shortcut, and the languages macOS keeps on this Mac.
struct TranslationSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var recording: ShortcutRecorder.Target?
    @State private var route: TranslationRoute?
    @State private var apple: AppleTranslator.Availability?
    @State private var downloading = false
    @State private var downloadFailed = false

    var body: some View {
        @Bindable var model = model
        let pair = model.translationPair
        let hk = model.settings.hotkeys
        SettingsGroup(title: tr("translate.pair"), footer: tr("translate.pairFooter")) {
            TranslationPairPicker()
        }
        SettingsGroup(title: tr("translate.style"), footer: tr("translate.styleFooter")) {
            TranslationStylePicker()
            Divider()
            if LocalModelServer.installed(LocalModelCatalog.editing) == nil {
                EditingModelRow()
            } else {
                SettingRow(title: tr("translate.style.model"), detail: tr("translate.route.onDeviceDetail")) {}
            }
        }
        SettingsGroup(title: tr("translate.engine"), footer: tr("translate.engineFooter")) {
            TranslationModelRow { Task { await refresh(model.translationPair) } }
            Divider()
            SettingRow(title: routeTitle, detail: downloadFailed ? tr("translate.downloadFailed") : routeDetail) {
                if apple == .needsDownload, route != .model {
                    Button(downloading ? tr("translate.downloading") : tr("translate.download")) { download(pair) }
                        .buttonStyle(PillButtonStyle(prominent: true)).disabled(downloading)
                }
            }
        }
        SettingsGroup(title: tr("shortcut.translate"), footer: tr("shortcut.translateDetail")) {
            SettingRow(title: tr("shortcut.translateOpen")) {
                HStack {
                    Toggle(tr("shortcut.translateOpen"), isOn: $model.settings.hotkeys.translateEnabled).labelsHidden().toggleStyle(.switch)
                    ShortcutRecorder(target: .translate, code: hk.translateKeyCode, modifiers: hk.translateModifiers, active: $recording) { code, mods in
                        model.settings.hotkeys.translateKeyCode = code
                        model.settings.hotkeys.translateModifiers = mods
                    }
                    .disabled(!hk.translateEnabled)
                }
            }
            if model.hotkeyStatus.translateConflict { Label(tr("shortcut.conflictOther"), systemImage: "exclamationmark.triangle").font(DS.Font.caption).foregroundStyle(DS.Palette.warning) }
        }
        .modifier(TranslationSessionProvider(host: model.translationHost, window: true))
        .task(id: pair) { await refresh(pair) }
    }

    private var routeTitle: String {
        switch route {
        case .model: tr("translate.route.model")
        case .onDevice: tr("translate.route.onDevice")
        case .provider(let name, _): tr("translate.route.provider", name)
        case .languagesMissing: tr("translate.languagesMissing")
        case .unavailable, .styleMissing: tr("translate.unavailable")
        case nil: "…"
        }
    }

    private var routeDetail: String? {
        switch route {
        case .model, .onDevice: tr("translate.route.onDeviceDetail")
        case .provider(_, true): tr("translate.route.localDetail")
        case .provider(_, false): tr("translate.route.cloudDetail")
        case .languagesMissing: tr("translate.route.downloadDetail")
        case .unavailable, .styleMissing: tr("translate.route.unavailableDetail")
        case nil: nil
        }
    }

    private func refresh(_ pair: TranslationPair) async {
        downloadFailed = false
        apple = await AppleTranslator.availability(pair)
        route = await model.translationRoute(pair)
    }

    private func download(_ pair: TranslationPair) {
        downloading = true
        downloadFailed = false
        Task {
            var failed = false
            do { try await model.translationHost.download(pair) } catch { failed = true }
            await refresh(pair)
            // Closing Apple's dialog is a choice, so only a pair that is still missing counts.
            downloadFailed = failed && apple == .needsDownload
            downloading = false
        }
    }
}

/// One model that runs in the app: what it is for, its size, download, remove.
struct LocalModelRow<Installed: View>: View {
    @Environment(AppModel.self) private var model
    var entry: LocalModel
    var title: String
    var detail: String
    var installer: RuntimeInstaller
    /// Runs after a download or removal, with the new state.
    var changed: (Bool) -> Void
    @ViewBuilder var whenInstalled: Installed
    @State private var installed: Bool

    init(entry: LocalModel, title: String, detail: String, installer: RuntimeInstaller, changed: @escaping (Bool) -> Void, @ViewBuilder whenInstalled: () -> Installed) {
        self.entry = entry
        self.title = title
        self.detail = detail
        self.installer = installer
        self.changed = changed
        self.whenInstalled = whenInstalled()
        _installed = State(initialValue: LocalModelServer.installed(entry) != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            SettingRow(title: title, detail: installed ? tr("models.onThisMac", entry.name, SpeechModelsGroup.rounded(entry.downloadBytes)) : detail) {
                if installed {
                    HStack(spacing: DS.Space.s) {
                        whenInstalled
                        Button(tr("engine.remove"), role: .destructive) {
                            Task {
                                await model.stopLocalModels()
                                RuntimeInstaller.removeLocal(entry)
                                refresh()
                            }
                        }
                        .buttonStyle(PillButtonStyle()).disabled(model.isBusy)
                    }
                } else if !installer.isRunning {
                    Button(tr("translate.download")) { installer.installLocal(entry) }.buttonStyle(PillButtonStyle(prominent: true))
                }
            }
            if installer.isRunning {
                let fraction: Double? = if case .downloadingModel(let f) = installer.stage { f } else { nil }
                HStack {
                    ProgressView(value: fraction).frame(maxWidth: .infinity)
                    if let fraction { Text(fraction, format: .percent.precision(.fractionLength(0))).font(DS.Font.caption.monospacedDigit()).foregroundStyle(DS.Palette.secondaryText) }
                    Button(tr("common.cancel")) { installer.cancel() }.buttonStyle(PillButtonStyle())
                }
            }
            if case .failed(let message) = installer.stage { Label(message, systemImage: "exclamationmark.triangle").font(DS.Font.caption).foregroundStyle(DS.Palette.warning) }
        }
        .onChange(of: installer.stage) { refresh() }
    }

    private func refresh() {
        let now = LocalModelServer.installed(entry) != nil
        if now != installed { installed = now; changed(now) }
    }
}

struct TranslationModelRow: View {
    @Environment(AppModel.self) private var model
    var changed: () -> Void

    var body: some View {
        let entry = LocalModelCatalog.translation
        LocalModelRow(entry: entry, title: tr("translate.model"), detail: tr("translate.modelDetail", SpeechModelsGroup.rounded(entry.downloadBytes)), installer: model.translationInstaller) { _ in changed() } whenInstalled: {}
    }
}

/// Editing and language tips without a service. A download only takes over when no service was
/// set up, so nobody's working setup changes by surprise.
struct EditingModelRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let entry = LocalModelCatalog.editing
        LocalModelRow(entry: entry, title: tr("editing.model"), detail: tr("editing.modelDetail", SpeechModelsGroup.rounded(entry.downloadBytes)), installer: model.editingInstaller) { installed in
            if !installed { model.useBuiltInEditor(false) } else if !(model.provider.isConfigured && (model.hasCredential || !model.provider.requiresCredential)) { model.useBuiltInEditor(true) }
        } whenInstalled: {
            if model.settings.provider.builtIn {
                Label(tr("models.inUse"), systemImage: "checkmark.circle.fill").font(DS.Font.caption).foregroundStyle(DS.Palette.success)
            } else {
                Button(tr("models.use")) { model.useBuiltInEditor(true) }.buttonStyle(PillButtonStyle(prominent: true))
            }
        }
    }
}

/// The two languages of a translation with the swap button between them: in settings and the introduction.
struct TranslationPairPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let pair = model.translationPair
        HStack(spacing: DS.Space.m) {
            languagePicker(tr("translate.from"), side: .from, pair: pair)
            Button { model.chooseTranslationPair(pair.swapped) } label: { Image(systemName: "arrow.left.arrow.right") }
                .buttonStyle(PillButtonStyle()).accessibilityLabel(tr("translate.swap")).help(tr("translate.swap"))
            languagePicker(tr("translate.to"), side: .to, pair: pair)
        }
    }

    private func languagePicker(_ title: String, side: TranslationPair.Side, pair: TranslationPair) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text(title).font(DS.Font.caption).foregroundStyle(DS.Palette.secondaryText)
            Picker(title, selection: Binding(get: { pair[side] }, set: { model.chooseTranslationPair(pair.choosing($0, for: side)) })) {
                Section { ForEach(TranslationLanguages.pinned, id: \.self) { Text(LanguageCatalog.info($0)?.nativeName ?? $0).tag($0) } }
                Section { ForEach(TranslationLanguages.others, id: \.self) { Text(LanguageCatalog.info($0)?.nativeName ?? $0).tag($0) } }
            }
            .labelsHidden()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The four ways a translation is written, with a line on what comes out.
struct TranslationStylePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let style = model.settings.translation.style
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Picker(tr("translate.style"), selection: Binding(get: { style }, set: { model.chooseTranslationStyle($0) })) {
                ForEach(TranslationStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            Text(style.detail).font(DS.Font.caption).foregroundStyle(DS.Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
        }
    }
}
