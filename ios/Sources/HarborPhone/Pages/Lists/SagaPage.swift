import HarborKit
import SwiftUI

struct SagaPage: View {
    let saga: Saga
    var body: some View { SoonPage(name: saga.name) }
}
