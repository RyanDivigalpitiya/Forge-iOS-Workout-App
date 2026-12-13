import Foundation

enum Validation {
    static let maxNameLength = 50
    /// Saved foods: Health Canada's names run to 142 characters
    /// ("Cereal, ready to eat, …, General Mills").
    static let maxFoodNameLength = 150

    /// Trims whitespace and returns the cleaned string, or nil if empty.
    /// Truncates to `maxLength` characters.
    static func trimmedName(_ raw: String, maxLength: Int = maxNameLength) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.count > maxLength ? String(trimmed.prefix(maxLength)) : trimmed
    }

    static func trimmedFoodName(_ raw: String) -> String? {
        trimmedName(raw, maxLength: maxFoodNameLength)
    }
}
