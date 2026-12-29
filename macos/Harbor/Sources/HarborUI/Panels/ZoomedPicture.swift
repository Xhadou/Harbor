import HarborKit
import SwiftUI

struct ZoomedPicture: Identifiable, Equatable {
    let id = UUID()
    let address: String
    let name: String
}

extension AppModel {
    func viewLarge(_ address: String, name: String) { viewing = ZoomedPicture(address: address, name: name) }
}
