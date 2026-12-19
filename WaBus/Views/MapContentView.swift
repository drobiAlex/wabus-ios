import MapKit
import SwiftUI

struct MapContentView: View {
    @Bindable var viewModel: MapViewModel
    let mapScope: Namespace.ID

    var body: some View {
        Map(position: $viewModel.cameraPosition, scope: mapScope) {
            UserAnnotation()

            routeOverlays

            stopAnnotations
            clusterAnnotations
            vehicleAnnotations
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {}
        .onMapCameraChange(frequency: .onEnd) { context in
            viewModel.onMapRegionChanged(context.region)
        }
    }

    @MapContentBuilder private var routeOverlays: some MapContent {
    // Casing under the route lines and the stop connectors
    ForEach(viewModel.activeRoutePolylines) { polyline in
        MapPolyline(coordinates: polyline.coordinates)
            .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
    }
    ForEach(viewModel.activeRouteConnectors) { connector in
        MapPolyline(coordinates: connector.coordinates)
            .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
    }

    // Coloured route lines and connectors
    ForEach(viewModel.activeRoutePolylines) { polyline in
        MapPolyline(coordinates: polyline.coordinates)
            .stroke(polyline.color, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
    }
    ForEach(viewModel.activeRouteConnectors) { connector in
        MapPolyline(coordinates: connector.coordinates)
            .stroke(connector.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }
    }

    @MapContentBuilder private var stopAnnotations: some MapContent {
    ForEach(viewModel.activeRouteStops) { stop in
        Annotation(stopLabel(for: stop), coordinate: stop.coordinate) {
            StopAnnotationView(
                stop: stop,
                color: viewModel.activeRouteStopColors[stop.id] ?? Color.busTint,
                isSelected: viewModel.selectedStop?.id == stop.id
            )
            .onTapGesture {
                viewModel.selectStop(stop)
            }
        }
        .zIndex(1)
    }
    }

    @MapContentBuilder private var clusterAnnotations: some MapContent {
    ForEach(viewModel.vehicleClusters) { cluster in
        Annotation("", coordinate: cluster.coordinate) {
            ClusterAnnotationView(cluster: cluster)
                .onTapGesture {
                    viewModel.zoomToCluster(cluster)
                }
        }
        .zIndex(2)
    }
    }

    @MapContentBuilder private var vehicleAnnotations: some MapContent {
    ForEach(viewModel.singleVehicles, id: \.key) { vehicle in
        Annotation("", coordinate: vehicle.coordinate) {
            VehicleAnnotationView(
                vehicle: vehicle,
                heading: viewModel.headings[vehicle.key],
                isSelected: viewModel.selectedVehicle?.key == vehicle.key
            )
            .onTapGesture {
                viewModel.selectVehicle(vehicle)
            }
        }
        .zIndex(viewModel.selectedVehicle?.key == vehicle.key ? 4 : 3)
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
