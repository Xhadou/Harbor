import HarborKit
import SwiftUI

// Pages that are being built; each goes away as its own page takes its place.

struct SoonPage: View {
    let name: String
    var body: some View { Nothing(symbol: "hammer", title: name).navigationTitle(name).navigationBarTitleDisplayMode(.inline) }
}

