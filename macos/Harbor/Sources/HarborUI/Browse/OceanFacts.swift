import HarborKit
import SwiftUI

/// The way into the facts, at the end of a child's page (play-page.tsx).
struct FactsTile: View {
    static let row = "facts"
    let model: AppModel
    let nav: CardNav
    let width: CGFloat

    var body: some View {
        let wide = min(width - Theme.pageInset * 2, 460)
        CardButton(id: CardID(row: Self.row, item: "open"), nav: nav, press: { rect in model.open(.facts, from: rect.map { PageOrigin(rect: $0, art: nil, aspect: 0.4) }) }) { lit in
            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: 0)
                Text(tr("Ocean Wonders")).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                Text(tr("Amazing true sea facts")).font(.system(size: 15)).foregroundStyle(.white.opacity(0.8))
            }
            .padding(22)
            .frame(width: wide, height: 180, alignment: .leading)
            .background(LinearGradient(colors: [Color(hex: 0x0C7F7A), Color(hex: 0x2BA66B)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(alignment: .topTrailing) {
                HStack(spacing: -4) {
                    ForEach(Array(["🐢", "🐳", "🪼"].enumerated()), id: \.offset) { i, pal in
                        Text(verbatim: pal).font(.system(size: 46)).offset(y: lit ? -6 : 0).animation(Motion.liftIn.delay(Double(i) * 0.06), value: lit)
                    }
                }
                .padding(18).accessibilityHidden(true)
            }
            .clipShape(.rect(cornerRadius: Theme.panelRadius))
            .lift(lit, width: wide)
        }
        .padding(.horizontal, Theme.pageInset)
        .id(Self.row)
    }
}

/// One true thing about the sea at a time, each over its picture (ocean-facts.tsx).
struct FactsScreen: View {
    let model: AppModel
    let active: Bool
    @State private var order = Self.facts.indices.shuffled()
    @State private var at = 0
    @State private var nav = CardNav()
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [.init(row: "next", items: ["next"])] }) { sizes in
            PageHeading(title: tr("Ocean Wonders"), under: true).padding(.bottom, 24)
            let width = sizes.available - Theme.pageInset, height = min(max((width * 0.5).rounded(), 300), 620), fact = Self.facts[order[at]]
            VStack(spacing: 22) {
                ZStack(alignment: .bottomLeading) {
                    RemoteImage(Self.commons + fact.picture, width: width, height: height).frame(width: width, height: height).clipped()
                    LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.25), .clear], startPoint: .bottom, endPoint: .top)
                    HStack(alignment: .bottom, spacing: 24) {
                        Text(verbatim: fact.words).font(.system(size: min(max(width * 0.03, 20), 32), weight: .semibold)).lineSpacing(3).foregroundStyle(.white).frame(maxWidth: 720, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text(verbatim: "Wikimedia Commons").font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).fixedSize()
                    }
                    .padding(28)
                }
                .frame(width: width, height: height)
                .background(Theme.elevated)
                .id(at)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: 70).combined(with: .opacity), removal: .offset(x: -70).combined(with: .opacity)))
                .clipShape(.rect(cornerRadius: Theme.panelRadius))
                ArtAction(id: CardID(row: "next", item: "next"), nav: nav, primary: true, title: tr("Another one"), symbol: "sparkles") {
                    withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { at = (at + 1) % order.count }
                }
                .id("next")
            }
            .frame(width: width)
            .padding(.horizontal, Theme.pageInset)
        }
        .onAppear { nav.home = CardID(row: "next", item: "next") }
    }

    private static let commons = "https://upload.wikimedia.org/wikipedia/commons/thumb/"
    /// In English in the released app too.
    private static let facts: [(words: String, picture: String)] = [
        ("Octopuses have three hearts and blue blood!", "5/57/Octopus2.jpg/960px-Octopus2.jpg"),
        ("A blue whale's heart is as big as a small car.", "1/1c/Anim1754_-_Flickr_-_NOAA_Photo_Library.jpg/960px-Anim1754_-_Flickr_-_NOAA_Photo_Library.jpg"),
        ("Starfish can regrow a whole arm if they lose one.", "c/c7/Starfish_montage.png/960px-Starfish_montage.png"),
        ("Whales sing songs that travel for miles under the sea.", "6/61/Humpback_Whale_underwater_shot.jpg/960px-Humpback_Whale_underwater_shot.jpg"),
        ("Sea otters hold hands while they sleep so they don't float apart.", "0/02/Sea_Otter_%28Enhydra_lutris%29_%2825169790524%29_crop.jpg/960px-Sea_Otter_%28Enhydra_lutris%29_%2825169790524%29_crop.jpg"),
        ("Seahorse dads are the ones who carry the babies.", "2/25/Hippocampus_hippocampus_%28on_Ascophyllum_nodosum%29.jpg/960px-Hippocampus_hippocampus_%28on_Ascophyllum_nodosum%29.jpg"),
        ("Crabs walk sideways, and they're really fast at it!", "7/71/Cancer_pagurus.jpg/960px-Cancer_pagurus.jpg"),
        ("Sharks grow new teeth their whole lives, row after row.", "5/56/White_shark.jpg/960px-White_shark.jpg"),
        ("The ocean covers more than half of our whole planet.", "d/db/Pacific_Ocean_as_viewed_from_GOES-18_on_September_23%2C_2023.jpg/960px-Pacific_Ocean_as_viewed_from_GOES-18_on_September_23%2C_2023.jpg"),
        ("Some jellyfish can glow in the dark like little lanterns.", "4/44/Jelly_cc11.jpg/960px-Jelly_cc11.jpg"),
        ("An octopus can squeeze through a hole the size of a coin.", "0/0b/Enteroctopus_dolfeini.jpg/960px-Enteroctopus_dolfeini.jpg"),
        ("Dolphins sleep with one eye open to stay safe.", "b/bc/Tursiops_truncatus_01-cropped.jpg/960px-Tursiops_truncatus_01-cropped.jpg"),
        ("A group of fish swimming together is called a school.", "b/b1/Sardines_-_%E9%B0%AF%28%E3%81%84%E3%82%8F%E3%81%97%29.jpg/960px-Sardines_-_%E9%B0%AF%28%E3%81%84%E3%82%8F%E3%81%97%29.jpg"),
        ("Sea turtles can live to be more than 100 years old.", "a/a3/Green_sea_turtle_%28Chelonia_mydas%29_Moorea.jpg/960px-Green_sea_turtle_%28Chelonia_mydas%29_Moorea.jpg"),
        ("Penguins can't fly in the air, but they fly underwater.", "a/a3/Aptenodytes_forsteri_-Snow_Hill_Island%2C_Antarctica_-adults_and_juvenile-8.jpg/960px-Aptenodytes_forsteri_-Snow_Hill_Island%2C_Antarctica_-adults_and_juvenile-8.jpg"),
        ("Coral reefs are built by tiny animals smaller than your fingernail.", "7/76/Blue_Linckia_Starfish.JPG/960px-Blue_Linckia_Starfish.JPG"),
        ("Clownfish live safely inside stinging anemones. The stings don't hurt them!", "f/f6/Clown_fish_in_the_Andaman_Coral_Reef.jpg/960px-Clown_fish_in_the_Andaman_Coral_Reef.jpg"),
        ("Electric eels can make their own electricity to light up their hunt.", "8/8f/Electric-eel.jpg/960px-Electric-eel.jpg"),
    ]
}
