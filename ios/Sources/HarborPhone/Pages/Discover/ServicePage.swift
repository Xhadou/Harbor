import HarborKit
import SwiftUI

struct ServicePage: View {
    let service: StreamingService
    var body: some View { SoonPage(name: service.name) }
}
