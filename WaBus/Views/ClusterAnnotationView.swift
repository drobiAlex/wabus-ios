import SwiftUI

struct ClusterAnnotationView: View {
    let cluster: VehicleCluster

    var body: some View {
        ZStack {
            Circle()
                .fill(cluster.type?.color ?? .mixedTint)
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .overlay(Circle().strokeBorder(.white.opacity(0.65), lineWidth: 1.5).padding(4))
                .frame(width: 38, height: 38)
            Text(cluster.count > 99 ? "99+" : "\(cluster.count)")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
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
