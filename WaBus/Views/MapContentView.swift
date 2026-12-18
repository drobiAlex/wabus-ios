import MapKit
import SwiftUI

struct MapContentView: View {
    @Bindable var viewModel: MapViewModel
    let mapScope: Namespace.ID

    var body: some View {
        Map(position: $viewModel.cameraPosition, scope: mapScope) {
            UserAnnotation()

            // White outline under route lines
            ForEach(viewModel.activeRoutePolylines) { polyline in
                MapPolyline(coordinates: polyline.coordinates)
                    .stroke(.white.opacity(0.8), lineWidth: 6)
            }

            // Colored route lines
            ForEach(viewModel.activeRoutePolylines) { polyline in
                MapPolyline(coordinates: polyline.coordinates)
                    .stroke(polyline.color.opacity(0.9), lineWidth: 3)
            }

            ForEach(viewModel.activeRouteStops) { stop in
                Annotation(stopLabel(for: stop), coordinate: stop.coordinate) {
                    StopAnnotationView(
                        stop: stop,
                        color: viewModel.activeRouteStopColors[stop.id] ?? .blue,
                        isSelected: viewModel.selectedStop?.id == stop.id
                    )
                    .onTapGesture {
                        viewModel.selectStop(stop)
                    }
                }
            }

            ForEach(viewModel.vehicleClusters) { cluster in
                Annotation("\(cluster.count)", coordinate: cluster.coordinate) {
                    ClusterAnnotationView(cluster: cluster)
                        .onTapGesture {
                            viewModel.zoomToCluster(cluster)
                        }
                }
            }

            ForEach(viewModel.singleVehicles, id: \.key) { vehicle in
                Annotation(vehicle.line, coordinate: vehicle.coordinate) {
                    VehicleAnnotationView(
                        vehicle: vehicle,
                        heading: viewModel.headings[vehicle.key],
                        isSelected: viewModel.selectedVehicle?.key == vehicle.key,
                        fillColor: viewModel.lineColors[vehicle.line],
                        textColor: viewModel.lineTextColors[vehicle.line] ?? .white
                    )
                    .onTapGesture {
                        viewModel.selectVehicle(vehicle)
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {}
        .onMapCameraChange(frequency: .onEnd) { context in
            viewModel.onMapRegionChanged(context.region)
        }
    }

    private func stopLabel(for stop: Stop) -> String {
        let isSelected = viewModel.selectedStop?.id == stop.id
        if isSelected { return stop.name }
        switch viewModel.zoomLevel {
        case .high: return stop.name
        case .medium, .low: return ""
        }
    }
}
