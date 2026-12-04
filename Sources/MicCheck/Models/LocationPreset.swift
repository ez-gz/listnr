import Foundation

enum LocationPreset: String, CaseIterable, Identifiable {
    case quiet
    case loud

    var id: Self { self }
    var title: String { rawValue.capitalized }

    static func migrated(from location: String?) -> Self {
        location?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "loud" ? .loud : .quiet
    }
}
