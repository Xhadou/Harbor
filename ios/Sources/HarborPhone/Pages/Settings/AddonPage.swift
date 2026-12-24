import HarborKit
import SwiftUI

struct AddonPage: View {
    let addon: DirectoryAddon
    var body: some View { SoonPage(name: addon.name) }
}
