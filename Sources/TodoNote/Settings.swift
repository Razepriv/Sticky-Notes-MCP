import Foundation
import Observation

enum Place: String, CaseIterable {
    case onTop, onDesktop, menuBar

    var title: String {
        switch self {
        case .onTop: "Always on top"
        case .onDesktop: "On the desktop"
        case .menuBar: "Menu bar only"
        }
    }
}

/// The user's choices, remembered between launches.
@MainActor @Observable
final class Settings {
    @ObservationIgnored private let defaults: UserDefaults

    var place: Place { didSet { defaults.set(place.rawValue, forKey: "place") } }
    var continuesAfterApprove: Bool { didSet { defaults.set(continuesAfterApprove, forKey: "continuesAfterApprove") } }
    var isRolledUp: Bool { didSet { defaults.set(isRolledUp, forKey: "isRolledUp") } }
    /// The note's top left corner on the screen. Nil until the user has moved it.
    var corner: CGPoint? {
        didSet { defaults.set(corner.map { [$0.x, $0.y] }, forKey: "corner") }
    }
    /// The `PATH` of the user's login shell, where `claude` and `codex` are found.
    var searchPath: String { didSet { defaults.set(searchPath, forKey: "searchPath") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        place = defaults.string(forKey: "place").flatMap(Place.init) ?? .onTop
        continuesAfterApprove = defaults.bool(forKey: "continuesAfterApprove")
        isRolledUp = defaults.bool(forKey: "isRolledUp")
        let saved = defaults.array(forKey: "corner") as? [Double] ?? []
        corner = saved.count == 2 ? CGPoint(x: saved[0], y: saved[1]) : nil
        searchPath = defaults.string(forKey: "searchPath") ?? ""
    }
}
