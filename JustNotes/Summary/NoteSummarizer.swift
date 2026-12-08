import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Summarizes notes with Apple Intelligence's on-device model (the Foundation Models
/// framework, iOS / iPadOS / macOS / visionOS 26 and later). Free, private and offline.
/// The app still supports iOS 17.6 and macOS 14, so everything is behind availability checks.
enum NoteSummarizer {
    /// Whether summaries can run now. Checked when the editor appears; it can change
    /// while the app runs (for example when the model finishes downloading).
    static var availability: SummaryAvailability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let availability = SystemLanguageModel.default.availability
            if case .available = availability { return .available }
            if case .unavailable(.appleIntelligenceNotEnabled) = availability { return .notEnabled }
            if case .unavailable(.modelNotReady) = availability { return .notReady }
        }
        #endif
        return .unsupported
    }

    static func summarize(
        title: String,
        text: String,
        progress: @escaping (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) async throws -> String {
        let availability = availability
        guard availability == .available else { throw SummaryError.unavailable(availability) }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let pipeline = SummaryPipeline(respond: respond, isTooLong: isTooLong, progress: progress)
            do {
                return try await pipeline.summarize(title: title, text: text)
            } catch let error as LanguageModelSession.GenerationError {
                throw summaryError(for: error)
            }
        }
        #endif
        throw SummaryError.unavailable(.unsupported)
    }

    #if canImport(FoundationModels)
    /// One request in a new session, so earlier requests don't fill the context window.
    @available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
    private static func respond(instructions: String, prompt: String) async throws -> String {
        let session = LanguageModelSession(instructions: instructions)
        // A low temperature keeps summaries close to the text; the cap keeps them short
        // and leaves most of the window for the note.
        let options = GenerationOptions(temperature: 0.3, maximumResponseTokens: 200)
        let response = try await session.respond(to: prompt, options: options)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
    private static func isTooLong(_ error: Error) -> Bool {
        guard let error = error as? LanguageModelSession.GenerationError else { return false }
        if case .exceededContextWindowSize = error { return true }
        return false
    }

    @available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
    private static func summaryError(for error: LanguageModelSession.GenerationError) -> SummaryError {
        if case .unsupportedLanguageOrLocale = error { return .unsupportedLanguage }
        if case .guardrailViolation = error { return .refused }
        if case .exceededContextWindowSize = error { return .tooLong }
        if case .assetsUnavailable = error { return .unavailable(.notReady) }
        return .failed(error.localizedDescription)
    }
    #endif
}
