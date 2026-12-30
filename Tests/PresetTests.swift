import Foundation

@main struct PresetTests {
    static func main() {
        let defaults = EPPPresets.defaults
        precondition(defaults[.performance] == 0)
        precondition(defaults[.balanced] == 128)
        precondition(defaults[.efficiency] == 255)
        precondition(defaults.matches(185).isEmpty)

        // Every slot accepts the full range independently, in any order.
        for n in 0...255 {
            let p = n, b = (n + 1) % 256, e = (n + 2) % 256
            let values = EPPPresets(performance: String(p), balanced: String(b), efficiency: String(e))!
            precondition(values[.performance] == p && values.matches(p) == [.performance])
            precondition(values[.balanced] == b && values.matches(b) == [.balanced])
            precondition(values[.efficiency] == e && values.matches(e) == [.efficiency])
        }
        for bad in ["", "-1", "+1", "256", "999", "1000", "1.5", " 32", "12\n", "１２３", "a"] {
            precondition(EPPPresets(performance: bad, balanced: "128", efficiency: "255") == nil)
            precondition(EPPPresets(performance: "0", balanced: bad, efficiency: "255") == nil)
            precondition(EPPPresets(performance: "0", balanced: "128", efficiency: bad) == nil)
        }
        let shared = EPPPresets(performance: "185", balanced: "64", efficiency: "185")!
        precondition(shared.matches(185) == [.performance, .efficiency])
        let same = EPPPresets(performance: "7", balanced: "7", efficiency: "7")!
        precondition(same.matches(7) == PresetKind.allCases)

        // Never read or overwrite the app's preferences or the actual CPU policy.
        let suite = "local.shiftcontrol.PresetTests." + UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let sentinel = Data("unrelated reading".utf8)
        store.set(sentinel, forKey: "LastConfirmedPolicy")
        precondition(EPPPresets.load(from: store) == defaults)
        let reversed = EPPPresets(performance: "255", balanced: "185", efficiency: "0")!
        for values in [reversed, shared, same, defaults] {
            values.save(to: store)
            let reopened = UserDefaults(suiteName: suite)!
            precondition(EPPPresets.load(from: reopened) == values)
            precondition(reopened.data(forKey: "LastConfirmedPolicy") == sentinel)
        }
        let key = "ShiftControl.EPPPresets.v1"
        var damaged = reversed.fields
        damaged["performance"] = "256"
        store.set(damaged, forKey: key)
        precondition(EPPPresets.load(from: store) == defaults)
        damaged.removeValue(forKey: "performance")
        store.set(damaged, forKey: key)
        precondition(EPPPresets.load(from: store) == defaults)
        store.set([255, 185, 0], forKey: key)
        precondition(EPPPresets.load(from: store) == defaults)
        print("Passed preset defaults, all 256 values per slot, invalid input, matching, duplicates, persistence, reset and damaged preferences.")
    }
}
