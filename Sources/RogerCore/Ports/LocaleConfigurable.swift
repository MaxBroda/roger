import Foundation

public protocol LocaleConfigurable: Sendable {
    func activeLocale() async -> Locale
    func availableLocales() async -> [Locale]
    func installedLocales() async -> [Locale]
    /// Downloads the model if needed.
    func use(_ locale: Locale) async throws
}
