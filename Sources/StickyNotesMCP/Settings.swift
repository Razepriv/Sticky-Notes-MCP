import Foundation
import Observation
import SwiftUI

enum Place: String, CaseIterable {
    case onDesktop, onTop, menuBar

    var title: String {
        switch self {
        case .onTop: "Always on top"
        case .onDesktop: "On the desktop"
        case .menuBar: "Menu bar only"
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .onDesktop: "It lies behind your windows. Click it, or its icon in the menu bar, to bring it to the front. It goes back when you are done."
        case .onTop: "It stays in front of all your windows."
        case .menuBar: "It shows when you click its icon in the menu bar."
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

    /// The days on which the note was cleared, for example "2026-12-24". A year of them is kept.
    var starDays: [String] { didSet { defaults.set(starDays, forKey: "starDays") } }

    /// The colors, the paper, and the creature.
    var look: Look {
        didSet {
            guard look != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(look), forKey: "look")
            onLook()
        }
    }
    @ObservationIgnored var onLook: () -> Void = {}
    var hasSound: Bool { didSet { defaults.set(hasSound, forKey: "hasSound") } }
    /// From 0 to 1.
    var volume: Double { didSet { defaults.set(volume, forKey: "volume") } }
    /// Whether the user's own scripts can use the note over HTTP. Off until the user turns it on.
    var hasAPI: Bool { didSet { defaults.set(hasAPI, forKey: "hasAPI") } }
    /// Whether the app has turned on Open at login once. After that it is the user's choice alone.
    var hasSetLogin: Bool { didSet { defaults.set(hasSetLogin, forKey: "hasSetLogin") } }
    /// Whether the app has offered to connect the agents. It does that once.
    var hasOfferedConnect: Bool { didSet { defaults.set(hasOfferedConnect, forKey: "hasOfferedConnect") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        place = defaults.string(forKey: "place").flatMap(Place.init) ?? .onDesktop
        continuesAfterApprove = defaults.bool(forKey: "continuesAfterApprove")
        isRolledUp = defaults.bool(forKey: "isRolledUp")
        let saved = defaults.array(forKey: "corner") as? [Double] ?? []
        corner = saved.count == 2 ? CGPoint(x: saved[0], y: saved[1]) : nil
        searchPath = defaults.string(forKey: "searchPath") ?? ""
        starDays = defaults.stringArray(forKey: "starDays") ?? []
        look = defaults.data(forKey: "look").flatMap { try? JSONDecoder().decode(Look.self, from: $0) } ?? Look()
        hasSound = defaults.object(forKey: "hasSound") as? Bool ?? true
        volume = min(1, max(0, defaults.object(forKey: "volume") as? Double ?? 0.5))
        hasAPI = defaults.bool(forKey: "hasAPI")
        hasSetLogin = defaults.bool(forKey: "hasSetLogin")
        hasOfferedConnect = defaults.bool(forKey: "hasOfferedConnect")
    }
}
