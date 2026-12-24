import HarborKit
import SwiftUI

struct PersonView: View {
    let person: PersonRef
    var body: some View { SoonPage(name: person.name) }
}
