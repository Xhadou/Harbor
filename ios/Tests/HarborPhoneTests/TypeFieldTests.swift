import Foundation
@testable import HarborKit
@testable import HarborPhone
import SwiftUI
import Testing

/// The sign-in page's fields, with a keyboard quicker than the page.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct TypeFieldTests {
    @Observable final class Held {
        var key = RecoveryKeyBlocks()
        var text = ""
    }

    private static let whole = "X4VG2NKWKWART9SPDXQR", blocks = "X4VG2-NKWKW-ART9S-PDXQR"

    private func stand(_ view: some View) -> (UIWindow, UITextField?) {
        let host = UIHostingController(rootView: view), window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        func field(_ v: UIView) -> UITextField? { v as? UITextField ?? v.subviews.lazy.compactMap(field).first }
        return (window, field(host.view))
    }

    /// Types it, now and then letting the page catch up, at another place each time.
    private func type(_ words: String, into f: UITextField, _ round: Int) async throws {
        // Without an app around it a control tells nobody.
        let page = try #require(f.delegate as? TypeField.Coordinator)
        for (i, letter) in words.enumerated() {
            f.insertText(String(letter))
            page.changed(f)
            switch (i + round) % 5 {
            case 0: try await Task.sleep(for: .milliseconds(round % 3 * 8 + 1))
            case 1, 2: await Task.yield()
            default: break
            }
        }
        try await Task.sleep(for: .milliseconds(80))
    }

    private struct KeyPage: View {
        @Bindable var held: Held
        var body: some View { StepKeyField(key: $held.key, me: .checking, typing: .constant(.checking), busy: false) {} }
    }

    private struct NamePage: View {
        @Bindable var held: Held
        var body: some View { StepField(label: "Name", text: $held.text, kind: .username, me: .checking, typing: .constant(.checking), lit: true) {} }
    }

    private struct CoveredPage: View {
        @Bindable var held: Held
        var body: some View { NamePage(held: held).environment(\.isCovered, held.text.isEmpty) }
    }

    /// A page may go on by itself while the opening covers it, and the keyboard stands over everything.
    @Test func noKeyboardComesUpUnderTheOpening() async throws {
        let held = Held(), (window, field) = stand(CoveredPage(held: held)), f = try #require(field)
        try await Task.sleep(for: .milliseconds(80))
        #expect(!f.isFirstResponder)
        held.text = "gone"
        for _ in 0..<100 where !f.isFirstResponder { try await Task.sleep(for: .milliseconds(20)) }
        #expect(f.isFirstResponder)
        window.isHidden = true
    }

    @Test func aKeyTypedQuicklyLosesNoLetter() async throws {
        for round in 0..<20 {
            let held = Held(), (window, field) = stand(KeyPage(held: held)), f = try #require(field)
            try await type(Self.whole, into: f, round)
            #expect(f.text == Self.blocks && held.key.isWhole, "round \(round): \(f.text ?? "")")
            window.isHidden = true
        }
    }

    @Test func aNameTypedQuicklyLosesNoLetter() async throws {
        for round in 0..<20 {
            let held = Held(), (window, field) = stand(NamePage(held: held)), f = try #require(field)
            try await type("quiet_harbour_keeper", into: f, round)
            #expect(f.text == "quiet_harbour_keeper" && held.text == f.text, "round \(round): \(f.text ?? "")")
            window.isHidden = true
        }
    }

    @Test func aKeyPutInFromOutsideStandsInItsBlocksAndGoesWithTheForm() async throws {
        let held = Held(), (window, field) = stand(KeyPage(held: held)), f = try #require(field)
        _ = held.key.paste(Self.whole)
        try await Task.sleep(for: .milliseconds(80))
        #expect(f.text == Self.blocks)
        held.key = RecoveryKeyBlocks()
        try await Task.sleep(for: .milliseconds(80))
        #expect(f.text == "")
        window.isHidden = true
    }
}
