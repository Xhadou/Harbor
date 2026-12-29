import Foundation

/// The sounds of the interface, computed the way the released app's oscillators make them (sfx.ts).
public enum SoundStyle: String, Sendable, CaseIterable { case glass, modern, retro, cinematic }

public enum InterfaceSound: Hashable, Sendable {
    case hover, click, open, close
    /// The arrow keys moved: among a page's lines and buttons, or among cards. `up` is up or left.
    case step, card(up: Bool)
    case volume(up: Bool)

    public static let all: [InterfaceSound] = [.hover, .click, .open, .close, .step, .card(up: true), .card(up: false), .volume(up: true), .volume(up: false)]
}

public enum SoundMaker {
    /// The whole sound at full volume, one channel.
    public static func samples(_ sound: InterfaceSound, _ style: SoundStyle, rate: Double) -> [Float] {
        var mix = Mix(rate: rate)
        for part in parts(sound, style) { mix.add(part) }
        return mix.samples.map(Float.init)
    }

    enum Shape { case sine, square, triangle }

    enum Part {
        case tone(Double, Shape, Double, Double, at: Double = 0)
        case glass(Double, Double, Double, ratio: Double = 2.76)
        /// The cinematic opening: a falling bass, and a shimmer over it.
        case fall, shimmer
    }

    static func parts(_ sound: InterfaceSound, _ style: SoundStyle) -> [Part] {
        switch (style, sound) {
        case (.glass, .hover): [.glass(2200, 0.05, 0.015)]
        case (.glass, .click): [.glass(1500, 0.08, 0.04)]
        case (.glass, .open): [.glass(720, 0.5, 0.04, ratio: 3)]
        case (.glass, .close): [.glass(560, 0.3, 0.03)]
        case (.glass, .step): [.glass(2000, 0.08, 0.012)]
        case (.glass, .card(let up)): [.glass(up ? 980 : 1120, 0.22, 0.03)]
        case (.glass, .volume(let up)): [.glass(up ? 1750 : 1250, 0.05, 0.012)]

        case (.modern, .hover): [.tone(1200, .sine, 0.015, 0.01)]
        case (.modern, .click): [.tone(400, .sine, 0.05, 0.035)]
        case (.modern, .open): [.tone(523.25, .sine, 0.3, 0.03), .tone(659.25, .sine, 0.3, 0.025), .tone(783.99, .sine, 0.3, 0.02)]
        case (.modern, .close): [.tone(392, .sine, 0.22, 0.03), .tone(329.63, .sine, 0.22, 0.02)]
        case (.modern, .step): [.tone(420, .sine, 0.03, 0.03)]
        case (.modern, .card): [.tone(310, .sine, 0.04, 0.045)]
        case (.modern, .volume(let up)): [.tone(up ? 620 : 420, .sine, 0.04, 0.02)]

        case (.retro, .hover): [.tone(740, .square, 0.016, 0.0035), .tone(880, .triangle, 0.018, 0.003, at: 0.01)]
        case (.retro, .click): [.tone(520, .square, 0.022, 0.007), .tone(360, .triangle, 0.028, 0.005, at: 0.012)]
        case (.retro, .open): [.tone(523, .triangle, 0.06, 0.012), .tone(659, .triangle, 0.045, 0.01, at: 0.015)]
        case (.retro, .close): [.tone(560, .triangle, 0.05, 0.01), .tone(430, .triangle, 0.06, 0.008, at: 0.035)]
        case (.retro, .step), (.retro, .card): [.tone(880, .square, 0.018, 0.004), .tone(1046, .square, 0.022, 0.0035, at: 0.012)]
        case (.retro, .volume(let up)): [.tone(up ? 780 : 560, .square, 0.04, 0.012)]

        case (.cinematic, .hover): [.tone(350, .sine, 0.04, 0.01)]
        case (.cinematic, .click): [.tone(180, .sine, 0.12, 0.02)]
        case (.cinematic, .open): [.fall, .shimmer]
        case (.cinematic, .close): [.tone(90, .sine, 0.4, 0.05)]
        case (.cinematic, .step), (.cinematic, .card): [.tone(200, .sine, 0.12, 0.01)]
        case (.cinematic, .volume(let up)): [.tone(up ? 220 : 150, .triangle, 0.07, 0.025)]
        }
    }

    private struct Mix {
        let rate: Double
        var samples: [Double] = []

        mutating func add(_ part: Part) {
            let rate = rate
            switch part {
            case .tone(let hz, let shape, let dur, let vol, let at):
                let wave = Wave(shape, hz, rate)
                write(at: at, for: dur + 0.01) { t in wave.at(hz * t) * Self.rise(t, to: vol, by: dur * 0.05, until: dur) }
            case .glass(let hz, let dur, let vol, let ratio):
                // The pitch trembles a little at first; what is above 4 kHz is softened.
                var phase = 0.0, low = LowPass(4000, rate)
                write(at: 0, for: dur) { t in
                    let y = low.pass(sin(2 * .pi * phase))
                    let depth = t < dur * 0.6 ? 6 * pow(0.01 / 6, t / (dur * 0.6)) : 0.01
                    phase += (hz + depth * sin(2 * .pi * hz * ratio * t)) / rate
                    return y * Self.rise(t, to: vol, by: 0.01, until: dur)
                }
            case .fall:
                var phase = 0.0
                write(at: 0, for: 1.3) { t in
                    let y = sin(2 * .pi * phase)
                    phase += (t < 0.35 ? 100 * pow(0.35, t / 0.35) : 35) / rate
                    return y * (t < 0.04 ? Self.curve(0.0001, 0.06, t / 0.04) : t < 1.2 ? Self.curve(0.06, 0.001, (t - 0.04) / 1.16) : 0.001)
                }
            case .shimmer:
                write(at: 0, for: 0.6) { t in
                    sin(2 * .pi * 900 * t) * (t < 0.05 ? Self.curve(0.0001, 0.012, t / 0.05) : t < 0.5 ? Self.curve(0.012, 0.0001, (t - 0.05) / 0.45) : 0.0001)
                }
            }
        }

        private mutating func write(at: Double, for long: Double, _ value: (Double) -> Double) {
            let from = Int((at * rate).rounded()), n = Int((long * rate).rounded())
            if samples.count < from + n { samples += Array(repeating: 0, count: from + n - samples.count) }
            for i in 0..<n { samples[from + i] += value(Double(i) / rate) }
        }

        /// Straight up from nothing, then down as a struck thing fades.
        private static func rise(_ t: Double, to vol: Double, by up: Double, until end: Double) -> Double {
            t < up ? vol * t / up : t < end ? curve(vol, 0.0001, (t - up) / (end - up)) : 0.0001
        }

        private static func curve(_ a: Double, _ b: Double, _ x: Double) -> Double { a * pow(b / a, x) }
    }

    /// One turn of an oscillator. A browser keeps three tables an octave, each without the overtones
    /// there is no room for at its pitch, and blends the two nearest; so does this, to sound the same.
    private struct Wave {
        private static let size = 4096
        private var table: [Double]?

        init(_ shape: Shape, _ hz: Double, _ rate: Double) {
            guard shape != .sine else { return }
            let band = max(0, 1 + 3 * log2(hz / (rate / 2 / 2048))), low = band.rounded(.down)
            var sum = [Double](repeating: 0, count: Self.size)
            // The peak of the fullest table, which all of them are measured by.
            let top = shape == .square ? 0.92597 : 1.23346
            for (band, share) in [(low, 1 - band + low), (low + 1, band - low)] {
                for n in stride(from: 1, through: Int(pow(2, -band / 3) * 2048), by: 2) {
                    let k = Double(n), part = share / top * (shape == .square ? 1 / k : (n % 4 == 1 ? 1 : -1) / (k * k))
                    for i in sum.indices { sum[i] += part * sin(2 * .pi * k * Double(i) / Double(Self.size)) }
                }
            }
            table = sum
        }

        func at(_ turns: Double) -> Double {
            guard let table else { return sin(2 * .pi * turns) }
            let x = (turns - turns.rounded(.down)) * Double(Self.size), i = Int(x) % Self.size
            return table[i] + (table[(i + 1) % Self.size] - table[i]) * (x - x.rounded(.down))
        }
    }

    private struct LowPass {
        private let b0: Double, b1: Double, a1: Double, a2: Double
        private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

        init(_ hz: Double, _ rate: Double) {
            // A web filter's Q is in decibels, 1 unless it is set.
            let w = 2 * .pi * hz / rate, alpha = sin(w) / (2 * pow(10, 1.0 / 20)), a0 = 1 + alpha
            b0 = (1 - cos(w)) / 2 / a0; b1 = (1 - cos(w)) / a0; a1 = -2 * cos(w) / a0; a2 = (1 - alpha) / a0
        }

        mutating func pass(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }
}
