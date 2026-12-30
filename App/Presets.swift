import Foundation

enum PresetKind: String, CaseIterable {
    case performance, balanced, efficiency
    var title: String { rawValue.capitalized }
}

// User shortcuts. Only assigned values are copied to the authorized switcher.
struct EPPPresets: Equatable {
    private static let key = "ShiftControl.EPPPresets.v1"
    static let defaults = EPPPresets(performance:"0",balanced:"128",efficiency:"255")!
    private let performance: Int
    private let balanced: Int
    private let efficiency: Int

    init?(performance: String, balanced: String, efficiency: String) {
        guard let p = parseEPP(performance), let b = parseEPP(balanced),
              let e = parseEPP(efficiency) else { return nil }
        self.performance = p
        self.balanced = b
        self.efficiency = e
    }

    subscript(_ kind: PresetKind) -> Int {
        switch kind {
        case .performance: return performance
        case .balanced: return balanced
        case .efficiency: return efficiency
        }
    }

    func matches(_ value: Int) -> [PresetKind] {
        PresetKind.allCases.filter { self[$0] == value }
    }

    var fields: [String:String] {
        Dictionary(uniqueKeysWithValues: PresetKind.allCases.map { ($0.rawValue,String(self[$0])) })
    }

    init?(fields: [String:String]) {
        self.init(performance:fields["performance"] ?? "",balanced:fields["balanced"] ?? "",
                  efficiency:fields["efficiency"] ?? "")
    }

    static func load(from store: UserDefaults = .standard) -> EPPPresets {
        guard let fields = store.dictionary(forKey:key) as? [String:String] else { return .defaults }
        return EPPPresets(fields:fields) ?? .defaults
    }

    func save(to store: UserDefaults = .standard) {
        store.set(fields,forKey:Self.key)
    }
}
