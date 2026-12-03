import GitLabCore
import SwiftUI

/// Instance health as a distinct symbol in its tone.
struct HealthIcon: View {
    let health: InstanceHealth

    var body: some View {
        Image(systemName: health.symbolName)
            .foregroundStyle(health.tone.foreground)
            .accessibilityLabel(health.title)
    }
}
