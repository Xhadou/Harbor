import HarborKit
import SwiftUI

struct SourcesSheet: View {
    let request: SourcesRequest
    var body: some View { SoonPage(name: request.title.name).presentationDetents([.medium, .large]) }
}
