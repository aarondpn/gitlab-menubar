import GitLabCore
import SwiftUI

/// Search, instance scope and role filter.
struct FilterBar: View {
    @Bindable var model: AppModel
    var isSearchFocused: FocusState<Bool>.Binding

    var body: some View {
        VStack(spacing: Space.m) {
            HStack(spacing: Space.s) {
                SearchField(text: $model.searchText, isFocused: isSearchFocused)
                if model.showsInstanceFilter {
                    InstanceFilterMenu(instances: model.enabledInstances, selection: $model.instanceFilter)
                }
            }
            RoleFilterControl(selection: $model.roleFilter, counts: counts)
        }
        .padding(.horizontal, Metrics.controlInset)
        .padding(.bottom, Space.ml)
    }

    private var counts: [RoleFilter: Int] {
        Dictionary(uniqueKeysWithValues: RoleFilter.allCases.map { ($0, model.count(for: $0)) })
    }
}
