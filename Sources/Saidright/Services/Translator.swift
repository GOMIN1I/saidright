import Foundation
import Observation
import SaidrightCore
import SwiftUI
import Translation

enum TranslationFailure: Error, Equatable {
    /// macOS has the pair but its languages are not downloaded yet.
    case languagesMissing
    /// Neither macOS nor a text provider can translate this pair.
    case unavailable
    /// The result did not look like a translation.
    case rejected
    case failed
}

/// What will translate a pair right now. Shown in the card, so it is always clear whether the
/// text leaves the Mac.
enum TranslationRoute: Equatable {
    /// Saidright's own translation model.
    case model
    /// Apple's translation in macOS.
    case onDevice
    case provider(name: String, local: Bool)
    case languagesMissing
    case unavailable
    /// The chosen style needs the editing model or a text service; without one the plain
    /// translation is used.
    case styleMissing
}

/// Apple's translation, on this Mac. macOS 26 lets an app translate directly; on macOS 15 a
/// view has to lend its session (`AppleTranslationHost`). macOS 14 has no such service.
@MainActor final class AppleTranslator {
    let host = AppleTranslationHost()
    private var pair: TranslationPair?
    private var box: AnyObject?

    enum Availability { case ready, needsDownload, unavailable }

    nonisolated static func language(_ id: String) -> Locale.Language { .init(identifier: id) }

    nonisolated static func availability(_ pair: TranslationPair) async -> Availability {
        guard #available(macOS 15.0, *) else { return .unavailable }
        if #available(macOS 26.4, *) { return await strategy(pair).availability }
        return reading(await LanguageAvailability().status(from: language(pair.from), to: language(pair.to)))
    }

    @available(macOS 15.0, *) private nonisolated static func reading(_ status: LanguageAvailability.Status) -> Availability {
        switch status {
        case .installed: .ready
        case .supported: .needsDownload
        default: .unavailable
        }
    }

    /// The careful translation where this Mac has it, otherwise the quick one. Without naming
    /// one, macOS decides by the SDK an app was built with.
    @available(macOS 26.4, *) nonisolated static func strategy(_ pair: TranslationPair) async -> (strategy: TranslationSession.Strategy, availability: Availability) {
        var found: [(TranslationSession.Strategy, Availability)] = []
        for option in [TranslationSession.Strategy.highFidelity, .lowLatency] {
            let state = reading(await LanguageAvailability(preferredStrategy: option).status(from: language(pair.from), to: language(pair.to)))
            if state == .ready { return (option, state) }
            found.append((option, state))
        }
        return found.first { $0.1 == .needsDownload } ?? (.highFidelity, .unavailable)
    }

    /// Loads the languages while the person still speaks, so the first result comes as fast as
    /// the next one.
    func prepare(_ pair: TranslationPair) {
        guard #available(macOS 26.0, *) else { return }
        Task { _ = try? await direct(pair).translate("1") }
    }

    func translate(_ text: String, pair: TranslationPair) async throws -> String {
        if #available(macOS 26.0, *), !Self.forcesHost {
            do { return try await direct(pair).translate(text) } catch is CancellationError { throw CancellationError() } catch {
                self.pair = nil // a broken session is not used twice
                throw TranslationFailure.failed
            }
        }
        guard #available(macOS 15.0, *) else { throw TranslationFailure.unavailable }
        return try await host.translate(text, pair: pair)
    }

    /// QA: use the macOS 15 way on a newer system.
    private static let forcesHost = ProcessInfo.processInfo.environment["SAIDRIGHT_QA_TRANSLATION_HOST"] != nil

    @available(macOS 26.0, *) private func direct(_ pair: TranslationPair) async -> DirectSession {
        if self.pair == pair, let known = box as? DirectSession { return known }
        let made: DirectSession
        if #available(macOS 26.4, *) { made = DirectSession(pair, strategy: await Self.strategy(pair).strategy) } else { made = DirectSession(pair) }
        self.pair = pair
        box = made
        return made
    }
}

/// The framework's session is not marked Sendable; requests here run one after another.
@available(macOS 26.0, *) private final class DirectSession: @unchecked Sendable {
    private let session: TranslationSession
    init(_ pair: TranslationPair) {
        session = TranslationSession(installedSource: AppleTranslator.language(pair.from), target: AppleTranslator.language(pair.to))
    }
    @available(macOS 26.4, *) init(_ pair: TranslationPair, strategy: TranslationSession.Strategy) {
        session = TranslationSession(installedSource: AppleTranslator.language(pair.from), target: AppleTranslator.language(pair.to), preferredStrategy: strategy)
    }
    func translate(_ text: String) async throws -> String { try await session.translate(text).targetText }
}

/// Requests that need a session from a view: translating on macOS 15, and downloading languages
/// (macOS shows its own dialog for that) on every version.
@MainActor @Observable final class AppleTranslationHost {
    enum Work { case translate(String), download }
    struct Request { let id = UUID(); let pair: TranslationPair; let work: Work; let reply: CheckedContinuation<String, Error> }

    private(set) var request: Request?
    /// Downloads belong to a normal window; the capsule must not open system dialogs.
    var wantsWindow: Bool { if case .download = request?.work { true } else { false } }

    func translate(_ text: String, pair: TranslationPair) async throws -> String { try await perform(.translate(text), pair: pair) }
    func download(_ pair: TranslationPair) async throws { _ = try await perform(.download, pair: pair) }

    private func perform(_ work: Work, pair: TranslationPair) async throws -> String {
        finish(.failure(CancellationError()))
        return try await withCheckedThrowingContinuation { continuation in
            let request = Request(pair: pair, work: work, reply: continuation)
            self.request = request
            // A view that never appears must not leave the dictation waiting.
            guard case .translate = work else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                if self?.request?.id == request.id { self?.finish(.failure(TranslationFailure.failed)) }
            }
        }
    }

    func finish(_ result: Result<String, Error>, id: UUID? = nil) {
        guard let current = request, id == nil || id == current.id else { return }
        request = nil
        current.reply.resume(with: result)
    }
}

/// Put on a visible view; does nothing while there is no request.
struct TranslationSessionProvider: ViewModifier {
    let host: AppleTranslationHost
    /// True for app windows (downloads), false for the capsule (translating).
    var window: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) { content.background(Provider(host: host, window: window)) } else { content }
    }

    @available(macOS 15.0, *) private struct Provider: View {
        let host: AppleTranslationHost
        let window: Bool
        @State private var configuration: TranslationSession.Configuration?

        var body: some View {
            Color.clear
                .onChange(of: host.request?.id, initial: true) {
                    guard let request = host.request, host.wantsWindow == window else { configuration = nil; return }
                    configuration = .init(source: AppleTranslator.language(request.pair.from), target: AppleTranslator.language(request.pair.to))
                }
                .translationTask(configuration) { session in
                    guard let request = host.request, host.wantsWindow == window else { return }
                    nonisolated(unsafe) let session = session
                    do {
                        switch request.work {
                        case .translate(let text): host.finish(.success(try await session.translate(text).targetText), id: request.id)
                        case .download: try await session.prepareTranslation(); host.finish(.success(""), id: request.id)
                        }
                    } catch { host.finish(.failure(TranslationFailure.failed), id: request.id) }
                }
        }
    }
}
