import Foundation

/// A saved timer on the phone, as offered on the watch's start list.
public struct TimerSummary: Equatable, Identifiable, Decodable {
    public var id: String
    public var name: String
    /// ARGB, as stored by the phone.
    public var color: Int
    public var totalTime: Int
    public var activeIntervals: Int
    public var sets: Int
    public var workTime: Int
    public var restTime: Int

    public init(
        id: String, name: String, color: Int = 0xFF2196F3, totalTime: Int,
        activeIntervals: Int, sets: Int = 1, workTime: Int, restTime: Int
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.totalTime = totalTime
        self.activeIntervals = activeIntervals
        self.sets = sets
        self.workTime = workTime
        self.restTime = restTime
    }

    enum CodingKeys: String, CodingKey {
        case id, name, color, totalTime, activeIntervals, sets, workTime, restTime
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        color = try c.decodeIfPresent(Int.self, forKey: .color) ?? 0xFF2196F3
        totalTime = try c.decodeIfPresent(Int.self, forKey: .totalTime) ?? 0
        activeIntervals = try c.decodeIfPresent(Int.self, forKey: .activeIntervals) ?? 0
        sets = try c.decodeIfPresent(Int.self, forKey: .sets) ?? 1
        workTime = try c.decodeIfPresent(Int.self, forKey: .workTime) ?? 0
        restTime = try c.decodeIfPresent(Int.self, forKey: .restTime) ?? 0
    }

    private struct List: Decodable {
        var timers: [TimerSummary]
    }

    /// Parses the phone's published timer list, or an empty list for bad data.
    public static func parseList(_ json: String?) -> [TimerSummary] {
        guard let data = json?.data(using: .utf8), !data.isEmpty else {
            return []
        }
        return (try? JSONDecoder().decode(List.self, from: data))?.timers ?? []
    }

    /// "4 sets · 20/20s · 11 min".
    public var details: String {
        var parts: [String] = []
        if sets > 1 {
            parts.append("\(sets) sets")
        }
        parts.append("\(workTime)/\(restTime)s")
        parts.append(
            totalTime >= 60
                ? "\(Int((Double(totalTime) / 60).rounded())) min" : "\(totalTime)s")
        return parts.joined(separator: " · ")
    }

    /// The colour's red, green and blue, from 0 to 1.
    public var rgb: (red: Double, green: Double, blue: Double) {
        (
            Double((color >> 16) & 0xFF) / 255,
            Double((color >> 8) & 0xFF) / 255,
            Double(color & 0xFF) / 255
        )
    }
}
