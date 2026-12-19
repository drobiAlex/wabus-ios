import MapKit
import os
import SwiftUI

@Observable
@MainActor
final class MapViewModel {
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "WaBus", category: "MapVM")
    // MARK: - State

    private var vehicles: [String: Vehicle] = [:]
    var cameraPosition: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 52.2297, longitude: 21.0122),
        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
    ))
    var visibleRegion: MKCoordinateRegion?
    var showBuses = true { didSet { recomputeFiltered() } }
    var showTrams = true { didSet { recomputeFiltered() } }
    var selectedVehicle: Vehicle?
    var isLoadingRoute = false
    var selectedStop: Stop?
    var connectionState: ConnectionState = .connecting
    var selectedLines: Set<String> = [] { didSet { recomputeFiltered() } }
    var headings: [String: Double] = [:]
    /// Heading taken from the route segment for vehicles drawn snapped onto a route shape (wins over `headings`).
    private(set) var snappedHeadings: [String: Double] = [:]
    let favouritesStore = FavouritesStore()
    var selectedDetent: PresentationDetent = .height(SheetLayout.collapsedHeight)

    // MARK: - Cached

    private(set) var filteredVehicles: [Vehicle] = []
    private(set) var busCount: Int = 0
    private(set) var tramCount: Int = 0
    private(set) var availableLines: [(line: String, type: VehicleType)] = []
    /// All bus/tram routes from the synced GTFS data (city-wide, not just what is on screen), naturally sorted by short name.
    private(set) var allRoutes: [Route] = []
    private var routeTypeByLine: [String: RouteType] = [:]

    // MARK: - Route & Stops

    private(set) var activeRoutePolylines: [RoutePolyline] = []
    private(set) var activeRouteStops: [Stop] = []
    /// Short curved branches from the route line to each stop that is off the line; computed once per overlay rebuild.
    private(set) var activeRouteConnectors: [RoutePolyline] = []
    private(set) var activeRouteStopColors: [String: Color] = [:]

    // MARK: - Zoom Level

    enum ZoomLevel {
        case low, medium, high
    }

    var zoomLevel: ZoomLevel {
        guard let span = visibleRegion?.span.latitudeDelta else { return .low }
        if span < 0.008 { return .high }
        if span < 0.04 { return .medium }
        return .low
    }

    // MARK: - Clustering

    private(set) var singleVehicles: [Vehicle] = []
    private(set) var vehicleClusters: [VehicleCluster] = []

    private static let maxAnnotations = 150

    // MARK: - Private

    private let wsService = WebSocketService()
    private var regionDebounceTask: Task<Void, Never>?
    private var wsMessageTask: Task<Void, Never>?
    private var wsStateTask: Task<Void, Never>?
    private var favouriteRefreshTask: Task<Void, Never>?
    private var gtfsSyncTask: Task<Void, Never>?
    private var lastWSMessageAt: Date?
    private var returnVehicleKey: String?
    private static let foregroundStaleAge: TimeInterval = 30
    private var _lineTypeKeys: Set<String> = []
    private var routeShapesCache: [String: (shapes: [RouteShape], fetchedAt: Date)] = [:]
    private var routeStopsCache: [String: (stops: [Stop], fetchedAt: Date)] = [:]
    private var routeFetchTasks: [String: Task<Void, Never>] = [:]
    private var selectedVehicleShapes: [RouteShape]?
    private let routeCacheTTL: TimeInterval = 600 // 10 minutes

    // MARK: - Lifecycle

    func start() {
        wsMessageTask = Task {
            let stream = await wsService.messageStream
            for await message in stream {
                handleMessage(message)
            }
        }

        wsStateTask = Task {
            let stream = await wsService.stateStream
            for await state in stream {
                connectionState = state
            }
        }

        Task { await wsService.connect() }

        startFavouriteRefresh()
        runGTFSSync()
    }

    /// Called when the app returns to the foreground after being in the background.
    func appDidBecomeActive() {
        let age = lastWSMessageAt.map { Date().timeIntervalSince($0) } ?? .infinity
        if connectionState != .connected || age > Self.foregroundStaleAge {
            logger.info("Foreground: connection state \(String(describing: self.connectionState), privacy: .public), last message \(Int(min(age, 99999)))s ago, forcing reconnect")
            Task { await wsService.forceReconnect() }
        }
        runGTFSSync()
    }

    /// Non-blocking GTFS sync; syncIfNeeded() itself decides whether a download is required.
    private func runGTFSSync() {
        guard gtfsSyncTask == nil else { return }
        gtfsSyncTask = Task {
            // Show cached routes straight away, then refresh after the (possible) download.
            await GTFSSyncManager.shared.loadCacheIfNeeded()
            await reloadRoutes()
            await GTFSSyncManager.shared.syncIfNeeded()
            gtfsSyncTask = nil
            await reloadRoutes()
            recomputeAvailableLines()
        }
    }

    private func reloadRoutes() async {
        let routes = await GTFSSyncManager.shared.getAllRoutes()
        var usable = routes.filter { $0.type != .other }
        usable.sort { $0.shortName.localizedStandardCompare($1.shortName) == .orderedAscending }
        var types: [String: RouteType] = [:]
        for route in usable where types[route.shortName] == nil {
            types[route.shortName] = route.type
        }
        allRoutes = usable
        routeTypeByLine = types
    }

    // MARK: - Line Colour

    /// Line colour: live vehicle type, else synced route type, else bus tint.
    /// Mode of a line: live vehicle, else synced route type, else bus.
    func vehicleType(forLine line: String) -> VehicleType {
        vehicleTypeForLine(line) ?? routeTypeByLine[line]?.vehicleType ?? .bus
    }

    func color(forLine line: String) -> Color {
        if let type = vehicleTypeForLine(line) {
            return type.color
        }
        if let routeType = routeTypeByLine[line] {
            return routeType.color
        }
        return VehicleType.busColor
    }

    /// Text colour for drawing on top of `color(forLine:)`.
    func textColor(forLine line: String) -> Color {
        .white
    }

    // MARK: - Favourites

    func addFavourite(_ fav: FavouriteLine) {
        favouritesStore.add(fav)
        recomputeFiltered()
    }

    func removeFavourite(_ fav: FavouriteLine) {
        favouritesStore.remove(fav)
        recomputeFiltered()
    }

    // MARK: - Vehicle Selection

    func selectVehicle(_ vehicle: Vehicle) {
        returnVehicleKey = nil
        let previousLine = selectedVehicle?.line
        selectedVehicle = vehicle
        selectedStop = nil
        selectedDetent = .medium

        // Load route for this vehicle's line
        if vehicle.line != previousLine {
            // Clear previous vehicle route if it wasn't in selectedLines
            if let prev = previousLine, !selectedLines.contains(prev) {
                routeFetchTasks[prev]?.cancel()
                routeFetchTasks[prev] = nil
            }
            fetchVehicleRouteData(for: vehicle.line)
        }
        recomputeFiltered()
    }

    /// Opens a live vehicle from elsewhere (e.g. a stop's arrival list): selects it, centres the map on it and
    /// collapses the sheet to the vehicle card.
    func focusVehicle(_ vehicle: Vehicle) {
        selectVehicle(vehicle)
        selectedDetent = .height(SheetLayout.collapsedHeight)
        withAnimation(DS.spring) {
            cameraPosition = .region(MKCoordinateRegion(
                center: selectedVehicle?.coordinate ?? vehicle.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
            ))
        }
    }

    // MARK: - Arrival matching

    private var liveVehiclesByLine: [String: [Vehicle]] = [:]
    private var liveShapesByLine: [String: [[CLLocationCoordinate2D]]] = [:]

    /// Fetches live vehicles (city-wide) and route shapes for the lines of imminent arrivals at a stop.
    func loadLiveContext(lines: Set<String>) async {
        for line in lines {
            if let fetched = try? await WaBusClient.shared.getVehicles(line: line) {
                liveVehiclesByLine[line] = fetched
            }
            if liveShapesByLine[line] == nil {
                var shapes = routeShapesCache[line]?.shapes
                if shapes == nil { shapes = try? await WaBusClient.shared.getRouteShape(line: line) }
                if let shapes { liveShapesByLine[line] = shapes.map(\.coordinates) }
            }
        }
    }

    /// Live vehicle per arrival id, for arrivals due within 30 minutes.
    func liveMatches(for arrivals: [StopTime], stop: Stop, now: Date) -> [String: Vehicle] {
        let soon = arrivals
            .filter { ($0.arrivalDate?.timeIntervalSince(now) ?? .infinity) <= 30 * 60 }
            .sorted { ($0.arrivalDate ?? .distantFuture) < ($1.arrivalDate ?? .distantFuture) }
        return ArrivalMatcher.assign(
            arrivals: soon, stop: stop.coordinate,
            vehiclesByLine: liveVehiclesByLine, shapesByLine: liveShapesByLine
        )
    }

    func deselectVehicle() {
        returnVehicleKey = nil
        if let line = selectedVehicle?.line, !selectedLines.contains(line) {
            routeFetchTasks[line]?.cancel()
            routeFetchTasks[line] = nil
        }
        selectedVehicle = nil
        selectedVehicleShapes = nil
        selectedStop = nil
        selectedDetent = .height(SheetLayout.collapsedHeight)
        rebuildRouteOverlays()
        recomputeFiltered()
    }

    func selectStop(_ stop: Stop) {
        returnVehicleKey = selectedVehicle?.key
        selectedVehicle = nil
        selectedStop = stop
        selectedDetent = .medium
        withAnimation(DS.spring) {
            cameraPosition = .region(MKCoordinateRegion(
                center: stop.coordinate,
                span: visibleRegion?.span ?? MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            ))
        }
        recomputeFiltered()
    }

    func deselectStop() {
        returnVehicleKey = nil
        selectedStop = nil
        selectedDetent = .height(SheetLayout.collapsedHeight)
    }

    /// True when the current stop was opened from a selected vehicle's route and that vehicle can be restored.
    var canReturnToVehicle: Bool {
        returnVehicleKey != nil
    }

    /// Re-selects the vehicle the user came from (if it still exists) and clears the stop.
    func returnToVehicle() {
        guard let key = returnVehicleKey else { return }
        returnVehicleKey = nil
        if let vehicle = vehicles[key] {
            selectVehicle(vehicle)
        }
    }

    // MARK: - Cluster Zoom

    func zoomToCluster(_ cluster: VehicleCluster) {
        guard let region = visibleRegion else { return }
        let newSpan = MKCoordinateSpan(
            latitudeDelta: region.span.latitudeDelta / 2.5,
            longitudeDelta: region.span.longitudeDelta / 2.5
        )
        withAnimation(DS.springHeavy) {
            cameraPosition = .region(MKCoordinateRegion(center: cluster.coordinate, span: newSpan))
        }
    }

    // MARK: - Map Region

    func onMapRegionChanged(_ region: MKCoordinateRegion) {
        visibleRegion = region
        clusterVehicles(filteredVehicles)
        regionDebounceTask?.cancel()
        regionDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let tiles = TileCalculator.visibleTileIds(for: region)
            await wsService.updateSubscriptions(tileIds: tiles)
            guard !Task.isCancelled else { return }
            pruneVehiclesOutside(tiles: tiles)
        }
    }

    // MARK: - Line Selection

    func selectLine(_ line: String) {
        selectedLines.insert(line)
        fetchRouteDataIfNeeded(for: line)
        fetchVehiclesForSelectedLine(line)
    }

    func deselectLine(_ line: String) {
        selectedLines.remove(line)
        routeFetchTasks[line]?.cancel()
        routeFetchTasks[line] = nil
        rebuildRouteOverlays()
    }

    func toggleLine(_ line: String) {
        if selectedLines.contains(line) {
            selectedLines.remove(line)
            routeFetchTasks[line]?.cancel()
            routeFetchTasks[line] = nil
            rebuildRouteOverlays()
        } else {
            selectedLines.insert(line)
            fetchRouteDataIfNeeded(for: line)
            fetchVehiclesForSelectedLine(line)
        }
    }

    /// Fetches a selected line's vehicles city-wide, so they show even outside the visible tiles.
    /// They are kept by `pruneVehiclesOutside` because selected lines are exempt from pruning.
    private func fetchVehiclesForSelectedLine(_ line: String) {
        Task {
            do {
                let fetched = try await WaBusClient.shared.getVehicles(line: line)
                guard selectedLines.contains(line) else { return }
                var updated = vehicles
                for vehicle in fetched {
                    updated[vehicle.key] = vehicle
                }
                vehicles = updated
                recomputeFiltered()
                recomputeAvailableLines()
            } catch {
                logger.debug("Failed to fetch vehicles for selected line \(line): \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Route Data

    private func fetchRouteDataIfNeeded(for line: String) {
        if let cached = routeShapesCache[line], Date().timeIntervalSince(cached.fetchedAt) < routeCacheTTL {
            rebuildRouteOverlays()
            return
        }
        isLoadingRoute = true
        routeFetchTasks[line] = Task {
            do {
                async let shapesReq = WaBusClient.shared.getRouteShape(line: line)
                async let stopsReq = WaBusClient.shared.getRouteStops(line: line)
                let (shapes, stops) = try await (shapesReq, stopsReq)
                guard !Task.isCancelled else { return }
                routeShapesCache[line] = (shapes, Date())
                routeStopsCache[line] = (stops, Date())
                rebuildRouteOverlays()
            } catch {
                logger.warning("Failed to fetch route data for line \(line): \(error.localizedDescription)")
            }
            isLoadingRoute = false
        }
    }

    private func fetchVehicleRouteData(for line: String) {
        isLoadingRoute = true
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let timeStr = formatter.string(from: Date())
        routeFetchTasks[line] = Task {
            do {
                async let shapesReq = WaBusClient.shared.getRouteShape(line: line, time: timeStr)
                async let stopsReq = WaBusClient.shared.getRouteStops(line: line)
                let (shapes, stops) = try await (shapesReq, stopsReq)
                guard !Task.isCancelled else { return }
                if let vehicle = selectedVehicle,
                   let direction = inferDirection(for: vehicle, from: shapes) {
                    selectedVehicleShapes = shapes.filter { $0.directionId == direction }
                } else {
                    selectedVehicleShapes = shapes
                }
                routeStopsCache[line] = (stops, Date())
                rebuildRouteOverlays()
            } catch {
                logger.warning("Failed to fetch vehicle route for line \(line): \(error.localizedDescription)")
            }
            isLoadingRoute = false
        }
    }

    // MARK: - Direction Inference

    private func inferDirection(for vehicle: Vehicle, from shapes: [RouteShape]) -> Int? {
        var distByDirection: [Int: Double] = [:]
        for shape in shapes {
            guard let dir = shape.directionId else { return nil }
            let dist = minimumDistance(from: vehicle, to: shape.points)
            if let existing = distByDirection[dir] {
                distByDirection[dir] = min(existing, dist)
            } else {
                distByDirection[dir] = dist
            }
        }
        guard distByDirection.count == 2 else { return nil }
        let sorted = distByDirection.sorted { $0.value < $1.value }
        let closest = sorted[0]
        let farthest = sorted[1]
        // Ambiguity threshold: if ratio < 2x, both directions are roughly equidistant
        guard farthest.value > closest.value * 2.0 else { return nil }
        return closest.key
    }

    private func minimumDistance(from vehicle: Vehicle, to points: [ShapePoint]) -> Double {
        let cosLat = cos(vehicle.lat * .pi / 180)
        var minDist = Double.greatestFiniteMagnitude
        for point in points {
            let dlat = point.lat - vehicle.lat
            let dlon = (point.lon - vehicle.lon) * cosLat
            let dist = dlat * dlat + dlon * dlon
            if dist < minDist { minDist = dist }
        }
        return minDist
    }

    private func rebuildRouteOverlays() {
        var polylines: [RoutePolyline] = []
        var stops: [Stop] = []
        var stopColors: [String: Color] = [:]
        var connectors: [RoutePolyline] = []
        var seenStopIds = Set<String>()

        // Collect lines to show: selectedLines + selected vehicle's line
        var linesToShow = selectedLines
        if let vehicleLine = selectedVehicle?.line {
            linesToShow.insert(vehicleLine)
        }

        // When a vehicle is selected, only show stops for its line
        let stopsOnlyForLine = selectedVehicle?.line

        for line in linesToShow {
            let routeColor = color(forLine: line)
            let shapes: [RouteShape]?
            if line == selectedVehicle?.line, let vehicleShapes = selectedVehicleShapes {
                shapes = vehicleShapes
            } else {
                shapes = routeShapesCache[line]?.shapes
            }
            if let shapes {
                for shape in shapes {
                    polylines.append(RoutePolyline(
                        id: shape.id,
                        coordinates: shape.coordinates,
                        color: routeColor
                    ))
                }
            }
            if stopsOnlyForLine == nil || line == stopsOnlyForLine {
                if let lineStops = routeStopsCache[line]?.stops {
                    for stop in lineStops {
                        if seenStopIds.insert(stop.id).inserted {
                            stops.append(stop)
                            stopColors[stop.id] = routeColor
                            if let shapes, let pts = RouteGeometry.connector(to: stop.coordinate, lines: shapes.map(\.coordinates)) {
                                connectors.append(RoutePolyline(id: "conn-\(stop.id)", coordinates: pts, color: routeColor))
                            }
                        }
                    }
                }
            }
        }

        activeRoutePolylines = polylines
        activeRouteStops = stops
        activeRouteStopColors = stopColors
        activeRouteConnectors = connectors
        recomputeFiltered()  // shapes may have just loaded: re-snap markers
    }

    private func vehicleTypeForLine(_ line: String) -> VehicleType? {
        for v in vehicles.values where v.line == line {
            return v.type
        }
        return nil
    }

    // MARK: - Route snapping

    /// Route shapes already in memory for a line (nothing is fetched for snapping).
    private func snapShapes(forLine line: String) -> [[CLLocationCoordinate2D]]? {
        if line == selectedVehicle?.line, let shapes = selectedVehicleShapes { return shapes.map(\.coordinates) }
        if let cached = routeShapesCache[line]?.shapes { return cached.map(\.coordinates) }
        return nil
    }

    /// Vehicles as drawn: raw GPS positions moved onto the line's route shape (within 60 m) when that shape is loaded.
    /// Same code path for every update, so markers do not jitter; the route heading replaces the GPS bearing.
    private func displayVehicles(_ input: [Vehicle]) -> [Vehicle] {
        var shapesByLine: [String: [[CLLocationCoordinate2D]]?] = [:]
        var headingsOut: [String: Double] = [:]
        let out = input.map { v -> Vehicle in
            if shapesByLine[v.line] == nil { shapesByLine[v.line] = .some(snapShapes(forLine: v.line)) }
            guard let shapes = shapesByLine[v.line] ?? nil,
                  let snap = RouteGeometry.snap(v.coordinate, bearing: v.bearing ?? headings[v.key], lines: shapes)
            else { return v }
            headingsOut[v.key] = snap.heading
            return v.moved(to: snap.coordinate)
        }
        snappedHeadings = headingsOut
        return out
    }

    // MARK: - Recompute

    private func recomputeFiltered() {
        // When a vehicle is selected, only show that one vehicle
        if let selected = selectedVehicle, let current = vehicles[selected.key] {
            let shown = displayVehicles([current])
            selectedVehicle = shown[0]
            filteredVehicles = [current]
            singleVehicles = shown
            vehicleClusters = []
            updateCounts()
            return
        }

        let favLines = Set(favouritesStore.lines.map(\.line))
        let showB = showBuses
        let showT = showTrams
        let selLines = selectedLines

        var all = vehicles.values.filter { vehicle in
            switch vehicle.type {
            case .bus: guard showB else { return false }
            case .tram: guard showT else { return false }
            }
            if !selLines.isEmpty {
                return selLines.contains(vehicle.line)
            }
            return true
        }

        updateCounts(from: all)

        // Cap annotations for map performance
        if all.count > Self.maxAnnotations {
            if !selLines.isEmpty || !favLines.isEmpty {
                let priority = all.filter { selLines.contains($0.line) || favLines.contains($0.line) }
                let rest = all.filter { !selLines.contains($0.line) && !favLines.contains($0.line) }
                all = Array(priority.prefix(Self.maxAnnotations))
                if all.count < Self.maxAnnotations {
                    all.append(contentsOf: rest.prefix(Self.maxAnnotations - all.count))
                }
            } else {
                all = Array(all.prefix(Self.maxAnnotations))
            }
        }

        filteredVehicles = all
        clusterVehicles(all)
    }

    private func updateCounts(from list: [Vehicle]? = nil) {
        let source = list ?? Array(vehicles.values)
        var bc = 0
        var tc = 0
        for v in source {
            switch v.type {
            case .bus: bc += 1
            case .tram: tc += 1
            }
        }
        busCount = bc
        tramCount = tc
    }

    private func clusterVehicles(_ vehicles: [Vehicle]) {
        guard let region = visibleRegion else {
            singleVehicles = displayVehicles(vehicles)
            vehicleClusters = []
            return
        }

        let gridSize = 10
        let cellW = region.span.longitudeDelta / Double(gridSize)
        let cellH = region.span.latitudeDelta / Double(gridSize)
        let minLat = region.center.latitude - region.span.latitudeDelta / 2
        let minLon = region.center.longitude - region.span.longitudeDelta / 2

        var grid: [Int: [Vehicle]] = [:]
        for v in vehicles {
            let col = min(gridSize - 1, max(0, Int((v.lon - minLon) / cellW)))
            let row = min(gridSize - 1, max(0, Int((v.lat - minLat) / cellH)))
            grid[row * gridSize + col, default: []].append(v)
        }

        var singles: [Vehicle] = []
        var clusters: [VehicleCluster] = []
        for (key, cell) in grid {
            if cell.count == 1 {
                singles.append(cell[0])
            } else {
                let avgLat = cell.reduce(0.0) { $0 + $1.lat } / Double(cell.count)
                let avgLon = cell.reduce(0.0) { $0 + $1.lon } / Double(cell.count)
                var bc = 0
                for v in cell where v.type == .bus { bc += 1 }
                clusters.append(VehicleCluster(
                    id: "cl-\(key)",
                    coordinate: CLLocationCoordinate2D(latitude: avgLat, longitude: avgLon),
                    count: cell.count,
                    type: bc == cell.count ? .bus : (bc == 0 ? .tram : nil)
                ))
            }
        }
        singleVehicles = displayVehicles(singles)
        vehicleClusters = clusters
    }

    private func recomputeAvailableLines() {
        var seen = Set<String>()
        var result: [(line: String, type: VehicleType)] = []
        for vehicle in vehicles.values {
            let key = "\(vehicle.type.rawValue)-\(vehicle.line)"
            if seen.insert(key).inserted {
                result.append((line: vehicle.line, type: vehicle.type))
            }
        }

        guard seen != _lineTypeKeys else { return }
        _lineTypeKeys = seen

        availableLines = result.sorted { lhs, rhs in
            if lhs.type != rhs.type { return lhs.type.rawValue < rhs.type.rawValue }
            let lNum = Int(lhs.line)
            let rNum = Int(rhs.line)
            if let l = lNum, let r = rNum { return l < r }
            if lNum != nil { return true }
            if rNum != nil { return false }
            return lhs.line < rhs.line
        }
    }

    // MARK: - Pruning

    /// Drops vehicles in tiles that are no longer subscribed, except selected/favourite lines and the selected vehicle.
    private func pruneVehiclesOutside(tiles: Set<String>) {
        let favLines = Set(favouritesStore.lines.map(\.line))
        let selLines = selectedLines
        let selectedKey = selectedVehicle?.key
        removeVehicles { vehicle in
            if tiles.contains(vehicle.tileId) { return false }
            if vehicle.key == selectedKey { return false }
            if favLines.contains(vehicle.line) || selLines.contains(vehicle.line) { return false }
            return true
        }
    }

    private func removeVehicles(where shouldRemove: (Vehicle) -> Bool) {
        let keys = vehicles.values.filter { shouldRemove($0) }.map(\.key)
        guard !keys.isEmpty else { return }
        for key in keys {
            vehicles.removeValue(forKey: key)
            headings.removeValue(forKey: key)
        }
        logger.info("Pruned \(keys.count) vehicles")
        recomputeFiltered()
        recomputeAvailableLines()
    }

    // MARK: - Message Handling

    private func handleMessage(_ message: WSInboundMessage) {
        lastWSMessageAt = Date()
        switch message {
        case .snapshot(let snapshot):
            handleSnapshot(snapshot)
        case .delta(let updates, let removes):
            handleDelta(updates: updates, removes: removes)
        case .pong:
            break
        }
    }

    /// Backend bearing wins; otherwise a real move (>= 20 m) gives a computed heading; otherwise the
    /// last good heading is kept. No heading at all means no arrow.
    private func applyHeading(for vehicle: Vehicle, previous: Vehicle?, into headings: inout [String: Double]) {
        if let heading = VehicleHeading.resolve(
            backendBearing: vehicle.bearing,
            lastGood: headings[vehicle.key],
            from: previous?.coordinate,
            to: vehicle.coordinate
        ) {
            headings[vehicle.key] = heading
        } else {
            headings.removeValue(forKey: vehicle.key)
        }
    }

    private func handleSnapshot(_ snapshot: [Vehicle]) {
        var updatedVehicles = vehicles
        var updatedHeadings = headings

        // Vehicles we knew in the snapshot's tiles but that are missing from it are gone.
        let snapshotKeys = Set(snapshot.map(\.key))
        let snapshotTiles = Set(snapshot.map(\.tileId))
        for (key, known) in vehicles where snapshotTiles.contains(known.tileId) && !snapshotKeys.contains(key) {
            updatedVehicles.removeValue(forKey: key)
            updatedHeadings.removeValue(forKey: key)
        }

        for vehicle in snapshot {
            applyHeading(for: vehicle, previous: updatedVehicles[vehicle.key], into: &updatedHeadings)
            updatedVehicles[vehicle.key] = vehicle
        }

        vehicles = updatedVehicles
        headings = updatedHeadings
        withAnimation(.easeInOut(duration: 0.8)) {
            recomputeFiltered()
        }
        recomputeAvailableLines()
    }

    private func handleDelta(updates: [Vehicle], removes: [String]) {
        var updatedVehicles = vehicles
        var updatedHeadings = headings
        var linesChanged = false

        for vehicle in updates {
            applyHeading(for: vehicle, previous: updatedVehicles[vehicle.key], into: &updatedHeadings)
            if updatedVehicles[vehicle.key] == nil {
                let lineKey = "\(vehicle.type.rawValue)-\(vehicle.line)"
                if !_lineTypeKeys.contains(lineKey) {
                    linesChanged = true
                }
            }
            updatedVehicles[vehicle.key] = vehicle
        }

        for key in removes {
            updatedVehicles.removeValue(forKey: key)
            updatedHeadings.removeValue(forKey: key)
        }

        vehicles = updatedVehicles
        headings = updatedHeadings
        withAnimation(.easeInOut(duration: 0.8)) {
            recomputeFiltered()
        }

        if linesChanged || !removes.isEmpty {
            recomputeAvailableLines()
        }
    }

    // MARK: - Favourite Refresh

    private func startFavouriteRefresh() {
        favouriteRefreshTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                await refreshFavouriteVehicles()
            }
        }
    }

    private func refreshFavouriteVehicles() async {
        var linesToRefresh = Set(favouritesStore.lines.map(\.line))
        linesToRefresh.formUnion(selectedLines)
        guard !linesToRefresh.isEmpty else { return }

        var updated = vehicles
        for line in linesToRefresh {
            do {
                let fetched = try await WaBusClient.shared.getVehicles(line: line)
                for vehicle in fetched {
                    updated[vehicle.key] = vehicle
                }
            } catch {
                logger.debug("Failed to refresh line \(line): \(error.localizedDescription)")
            }
        }
        vehicles = updated
        recomputeFiltered()
        recomputeAvailableLines()
    }
}
