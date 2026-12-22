import SwiftUI

struct CastPanel: View { let model: PlayerModel; var body: some View { EmptyView() } }
struct PartyPanel: View { let model: PlayerModel; var body: some View { EmptyView() } }
extension PlayerModel {
    var canCast: Bool { false }
    var casting: Bool { false }
}
