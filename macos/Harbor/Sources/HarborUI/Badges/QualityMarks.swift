import HarborKit
import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

// Harbor's own marks for picture, sound and release, drawn and not pictures: sharp at any size. No maker's logo.

/// A line of them.
struct QualityMarks: View {
    let marks: [QualityMark]
    /// How tall each stands; the rest of it follows.
    var height: CGFloat = 20

    var body: some View {
        HStack(spacing: height * 0.72) { ForEach(marks) { QualityMarkView(mark: $0, height: height).transition(.opacity) } }
            .fixedSize()
            // Names of formats, which no language turns round.
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityElement(children: .ignore).accessibilityLabel(marks.map(\.label).joined(separator: ", "))
    }
}

/// All of one face and one height, so that a line of them reads as one thing: a plate for how sharp the picture is, and
/// after it words with capitals of one size. A maker's name stands over what it is the name of.
struct QualityMarkView: View {
    let mark: QualityMark
    let height: CGFloat

    var body: some View {
        content.foregroundStyle(.white.opacity(0.92)).lineLimit(1).fixedSize().frame(height: height)
    }

    @ViewBuilder private var content: some View {
        switch mark {
        case .picture(let t): plate(t)
        case .release(let r, let t):
            HStack(spacing: height * 0.24) {
                Image(systemName: Self.symbol(r)).font(.system(size: height * 0.68, weight: .medium))
                word(t)
            }
        case .range(.dolbyVision): pair("DOLBY", "VISION")
        case .sound(.atmos): pair("DOLBY", "ATMOS")
        case .sound(.trueHD): pair("DOLBY", "TRUEHD")
        case .sound(.digitalPlus): pair("DOLBY", "DIGITAL+")
        case .sound(.digital): pair("DOLBY", "DIGITAL")
        case .sound(.dtsHDMA): pair("DTS-HD", "MASTER AUDIO")
        case .range, .imax, .sound(.dts), .channels: word(mark.label)
        }
    }

    private static func symbol(_ r: QualityMark.Release) -> String {
        switch r { case .disc: "opticaldisc"; case .web: "globe"; case .broadcast: "antenna.radiowaves.left.and.right"; case .camera: "video" }
    }

    private func word(_ t: String) -> some View { Text(t).font(.system(size: height * 0.72, weight: .semibold)).monospacedDigit() }

    /// Cut out of a white plate.
    private func plate(_ t: String) -> some View {
        Text(t).font(.system(size: height * 0.7, weight: .heavy)).blendMode(.destinationOut)
            .padding(.horizontal, height * 0.32).frame(height: height)
            .background(.white, in: .rect(cornerRadius: height * 0.24))
            .compositingGroup()
    }

    /// The name, and under it, smaller and spaced out to the same width, what it is.
    private func pair(_ name: String, _ kind: String) -> some View {
        let upper = height * 0.66, wide = Lettering.width(name, upper, .semibold)
        let lower = min(height * 0.4, wide / Lettering.width(kind, 1, .semibold) * 0.94)
        let apart = max(0, wide - Lettering.width(kind, lower, .semibold)) / CGFloat(max(kind.count - 1, 1))
        return VStack(alignment: .leading, spacing: height * 0.16) {
            Text(name).font(.system(size: upper, weight: .semibold)).fixedSize().frame(height: upper * Lettering.capital)
            // The last letter's own space would push the line off its middle.
            Text(kind).font(.system(size: lower, weight: .semibold)).tracking(apart).fixedSize().padding(.trailing, -apart).frame(height: lower * Lettering.capital).opacity(0.85)
        }
    }
}

/// How wide the system's letters are, for one line to be set to another's width.
@MainActor private enum Lettering {
    /// A capital's height against the size of the type.
    static let capital: CGFloat = 0.705

    #if canImport(AppKit)
    typealias Face = NSFont
    #else
    typealias Face = UIFont
    #endif

    static func width(_ t: String, _ size: CGFloat, _ weight: Face.Weight) -> CGFloat {
        (t as NSString).size(withAttributes: [.font: Face.systemFont(ofSize: size, weight: weight)]).width
    }
}
