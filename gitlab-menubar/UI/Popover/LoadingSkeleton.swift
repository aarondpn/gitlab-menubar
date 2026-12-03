import SwiftUI

/// Placeholder rows shaped like real ones while the first load runs.
struct LoadingSkeleton: View {
    @State private var dimmed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshotRendering) private var isSnapshot

    private let titleWidths: [CGFloat] = [292, 236, 268, 204, 250]
    private let metaWidths: [CGFloat] = [96, 120, 84, 110, 92]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SkeletonBar(width: 120, height: 9)
                .padding(.leading, Metrics.rowPaddingH)
                .padding(.top, Space.l + 2)
                .padding(.bottom, Space.ml)
            ForEach(titleWidths.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: Metrics.rowColumnGap) {
                    Circle().fill(Color.primary.opacity(0.08)).frame(width: Metrics.avatar, height: Metrics.avatar)
                    VStack(alignment: .leading, spacing: 8) {
                        SkeletonBar(width: titleWidths[index], height: 11)
                        HStack(spacing: Space.s) {
                            SkeletonBar(width: 88, height: 15, radius: Radius.chip)
                            SkeletonBar(width: metaWidths[index], height: 9)
                            Spacer()
                            SkeletonBar(width: 14, height: 14, radius: 7)
                        }
                    }
                }
                .padding(.horizontal, Metrics.rowPaddingH)
                .padding(.vertical, Metrics.rowPaddingV + 2)
            }
        }
        .padding(.horizontal, Metrics.listInset)
        .padding(.bottom, Space.m)
        .opacity(dimmed ? 0.45 : 1)
        .onAppear {
            guard !reduceMotion, !isSnapshot else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dimmed = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading merge requests")
    }
}

struct SkeletonBar: View {
    let width: CGFloat
    let height: CGFloat
    var radius: CGFloat = 4

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.primary.opacity(0.08))
            .frame(width: width, height: height)
    }
}
