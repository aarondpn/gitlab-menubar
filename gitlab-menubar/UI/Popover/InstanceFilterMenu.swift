import GitLabCore
import SwiftUI

/// Instance scope picker (only shown with more than one enabled instance).
struct InstanceFilterMenu: View {
    let instances: [GitLabInstance]
    @Binding var selection: UUID?

    var body: some View {
        Picker("Instance", selection: $selection) {
            Text("All instances").tag(UUID?.none)
            Divider()
            ForEach(instances) { instance in
                Text(instance.name).tag(UUID?.some(instance.id))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .help("Show merge requests from one instance")
        .accessibilityLabel("Instance")
    }
}
