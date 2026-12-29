import HarborKit
import Observation
import SwiftUI

struct ArtTile: View {
    let tile: TileList.Tile
    let art: TileArt
    let width: CGFloat
    let lit: Bool

    var body: some View {
        TileCard(name: tile.name, note: tile.note, art: art.known(tile.id), hue: tile.hue, width: width, lit: lit)
            .task { await art.ask(tile) }
    }
}
