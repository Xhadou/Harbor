import Foundation

/// The two notes a reminder plays, made as the released app makes them (reminders.ts, `playTone`).
public enum ReminderTone {
    private struct Note { var hertz: Double, at: Double, lasts: Double }
    private static let rate = 44_100

    /// A mono 16-bit WAV; nil for silence.
    public static func wave(_ tone: Reminder.Tone) -> Data? {
        let notes: [Note], round: Bool
        switch tone {
        case .silent: return nil
        case .chime: notes = [Note(hertz: 880, at: 0.02, lasts: 0.22), Note(hertz: 1174.7, at: 0.18, lasts: 0.3)]; round = true
        case .pulse: notes = [Note(hertz: 523.25, at: 0.02, lasts: 0.18), Note(hertz: 523.25, at: 0.26, lasts: 0.26)]; round = false
        }
        let length = Int((notes.map { $0.at + $0.lasts }.max()! + 0.08) * Double(rate))
        var out = [Double](repeating: 0, count: length)
        for n in notes {
            let from = Int(n.at * Double(rate))
            for i in 0..<Int(n.lasts * Double(rate)) where from + i < length {
                let t = Double(i) / Double(rate), turn = (t * n.hertz).truncatingRemainder(dividingBy: 1)
                let shape = round ? sin(2 * .pi * turn) : 1 - 4 * abs((turn + 0.25).truncatingRemainder(dividingBy: 1) - 0.5)
                // Up in 20 ms, then away to nothing.
                let loud = t < 0.02 ? 0.18 * t / 0.02 : 0.18 * pow(0.0001 / 0.18, (t - 0.02) / (n.lasts - 0.02))
                out[from + i] += shape * loud
            }
        }
        var data = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: "RIFF".utf8); put(UInt32(36 + length * 2)); data.append(contentsOf: "WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: "data".utf8); put(UInt32(length * 2))
        for s in out { put(Int16(max(-1, min(1, s)) * 32_767)) }
        return data
    }
}
