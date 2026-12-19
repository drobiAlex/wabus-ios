import SwiftUI

struct ClusterAnnotationView: View {
    let cluster: VehicleCluster

    var body: some View {
        ZStack {
            Circle()
                .fill(cluster.type?.color ?? .mixedTint)
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .frame(width: 36, height: 36)
            Text(cluster.count > 99 ? "99+" : "\(cluster.count)")
                .font(DS.smallBold)
                .monospacedDigit()
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
        }
        .frame(minWidth: DS.Size.minTapTarget, minHeight: DS.Size.minTapTarget)
        .contentShape(Circle())
        .accessibilityLabel("\(cluster.count) vehicles clustered")
        .accessibilityHint("Double tap to zoom in.")
    }
}
