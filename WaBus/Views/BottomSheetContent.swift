import SwiftUI

struct BottomSheetContent: View {
    @Bindable var viewModel: MapViewModel

    var body: some View {
        if let vehicle = viewModel.selectedVehicle {
            VehicleSheetContent(viewModel: viewModel, vehicle: vehicle)
        } else if let stop = viewModel.selectedStop {
            StopSheetContent(viewModel: viewModel, stop: stop)
        } else {
            DefaultSheetContent(viewModel: viewModel)
        }
    }
}

// MARK: - Default Sheet Content

private struct DefaultSheetContent: View {
    @Bindable var viewModel: MapViewModel
    @State private var searchText = ""
    @State private var selectedType: VehicleType?
    @State private var stopResults: [Stop] = []

    private static let maxRouteResults = 60
    private static let maxStopResults = 30

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedQuery.isEmpty
    }

    /// City-wide line matches (from synced GTFS routes), honouring the bus/tram filter.
    private var routeResults: [Route] {
        let query = trimmedQuery
        var prefixMatches: [Route] = []
        var otherMatches: [Route] = []
        for route in viewModel.allRoutes {
            if let selectedType, route.type.vehicleType != selectedType { continue }
            if route.shortName.lowercased().hasPrefix(query.lowercased()) {
                prefixMatches.append(route)
            } else if route.shortName.localizedCaseInsensitiveContains(query)
                        || route.longName.localizedCaseInsensitiveContains(query) {
                otherMatches.append(route)
            }
        }
        return Array((prefixMatches + otherMatches).prefix(Self.maxRouteResults))
    }

    private var filteredLines: [(line: String, type: VehicleType)] {
        var result = viewModel.availableLines
        if let selectedType {
            result = result.filter { $0.type == selectedType }
        }
        return result
    }

    private var groupedLines: [VehicleType: [String]] {
        var result: [VehicleType: [String]] = [:]
        for item in filteredLines {
            result[item.type, default: []].append(item.line)
        }
        return result
    }

    private var busLineCount: Int {
        viewModel.availableLines.filter { $0.type == .bus }.count
    }

    private var tramLineCount: Int {
        viewModel.availableLines.filter { $0.type == .tram }.count
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Filter pills — always visible at collapsed
                filterPills
                    .padding(.top, DS.Spacing.lg)

                // Title — visible at half+
                HStack {
                    Text("Lines")
                        .font(.title2.bold())
                    Spacer()
                    Button {
                        withAnimation(DS.spring) {
                            viewModel.selectedDetent = .large
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.gray, Color(.tertiarySystemFill))
                            .frame(width: DS.Size.minTapTarget, height: DS.Size.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Browse all lines")
                }
                .padding(.horizontal, DS.Spacing.gutter)
                .padding(.top, DS.Spacing.xl)
                .padding(.bottom, DS.Spacing.md)

                // Search bar
                HStack(spacing: DS.Spacing.sm + DS.Spacing.xs) {
                    Image(systemName: "magnifyingglass")
                        .font(.body)
                        .foregroundStyle(.secondary)
                    TextField("Search lines and stops", text: $searchText)
                        .font(.body)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(width: DS.Size.minTapTarget, height: DS.Size.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, DS.Spacing.md)
                .frame(minHeight: DS.Size.minTapTarget)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                        .fill(Color(.tertiarySystemFill))
                )
                .padding(.horizontal, DS.Spacing.gutter)
                .padding(.bottom, DS.Spacing.lg)

                // Line list filter (filters the list below, not the map)
                Picker("Filter lines by type", selection: $selectedType) {
                    Text("All \(viewModel.availableLines.count)").tag(VehicleType?.none)
                    Text("Buses \(busLineCount)").tag(VehicleType?.some(.bus))
                    Text("Trams \(tramLineCount)").tag(VehicleType?.some(.tram))
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, DS.Spacing.gutter)
                .padding(.bottom, DS.Spacing.lg)

                if isSearching {
                    searchResultsContent
                } else {
                    liveLinesContent
                }
            }
        }
        .task(id: searchText) {
            await runStopSearch()
        }
    }

    // MARK: - Live Lines (empty search)

    @ViewBuilder
    private var liveLinesContent: some View {
        let grouped = groupedLines
        if let buses = grouped[.bus], !buses.isEmpty {
            lineSection(title: "Buses", lines: buses, type: .bus)
        }
        if let trams = grouped[.tram], !trams.isEmpty {
            lineSection(title: "Trams", lines: trams, type: .tram)
        }

        if viewModel.availableLines.isEmpty {
            ContentUnavailableView(
                "No Lines Available",
                systemImage: "bus",
                description: Text("Waiting for vehicle data...")
            )
            .padding(.top, 60)
        } else if filteredLines.isEmpty {
            ContentUnavailableView(
                "No Lines",
                systemImage: "bus",
                description: Text("No lines match this filter.")
            )
            .padding(.top, 60)
        }
    }

    // MARK: - City-wide Search Results

    @ViewBuilder
    private var searchResultsContent: some View {
        let routes = routeResults
        if !routes.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                searchSectionHeader(title: "Lines", count: routes.count)
                LazyVStack(spacing: 0) {
                    ForEach(routes) { route in
                        RouteResultRow(viewModel: viewModel, route: route)
                        if route.id != routes.last?.id {
                            Divider()
                                .padding(.leading, DS.Spacing.gutter + 56 + 12)
                        }
                    }
                }
            }
            .padding(.bottom, DS.Spacing.lg)
        }

        if !stopResults.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                searchSectionHeader(title: "Stops", count: stopResults.count)
                LazyVStack(spacing: 0) {
                    ForEach(stopResults) { stop in
                        stopResultRow(stop)
                        if stop.id != stopResults.last?.id {
                            Divider()
                                .padding(.leading, 20 + 28 + 14)
                        }
                    }
                }
            }
            .padding(.bottom, DS.Spacing.lg)
        }

        if routes.isEmpty && stopResults.isEmpty {
            ContentUnavailableView.search(text: searchText)
                .padding(.top, 60)
        }
    }

    private func searchSectionHeader(title: String, count: Int) -> some View {
        HStack {
            Text(title.uppercased())
                .font(.footnote.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(count)")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, DS.Spacing.gutter)
    }

    private func stopResultRow(_ stop: Stop) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "mappin.circle.fill")
                .font(.title3)
                .foregroundStyle(VehicleType.busColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(stop.name)
                    .font(.body)
                Text(stop.code)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, DS.Spacing.gutter)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .onTapGesture {
            searchText = ""
            stopResults = []
            viewModel.selectStop(stop)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Stop \(stop.name), \(stop.code)")
        .accessibilityAddTraits(.isButton)
    }

    /// Debounced (250 ms) stop search; `.task(id:)` cancels the previous run when the text changes.
    private func runStopSearch() async {
        let query = trimmedQuery
        guard query.count >= 2 else {
            stopResults = []
            return
        }
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        let found = await GTFSSyncManager.shared.searchStops(query: query)
        if Task.isCancelled { return }
        let sorted = found.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.code < rhs.code
        }
        stopResults = Array(sorted.prefix(Self.maxStopResults))
    }

    // MARK: - Filter Pills (collapsed bar)

    private var filterPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                typePill(
                    type: .bus,
                    isActive: viewModel.showBuses,
                    count: viewModel.busCount
                ) {
                    viewModel.showBuses.toggle()
                }

                typePill(
                    type: .tram,
                    isActive: viewModel.showTrams,
                    count: viewModel.tramCount
                ) {
                    viewModel.showTrams.toggle()
                }

                if !viewModel.favouritesStore.lines.isEmpty {
                    Color.clear.frame(width: 6, height: 1)
                }

                ForEach(viewModel.favouritesStore.lines) { fav in
                    let isSelected = viewModel.selectedLines.contains(fav.line)
                    favouritePill(fav: fav, isSelected: isSelected)
                }

                if viewModel.favouritesStore.lines.isEmpty {
                    Text("Star a line to pin it here")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, DS.Spacing.xs)
                }
            }
            .padding(.horizontal, DS.Spacing.gutter)
        }
    }

    // MARK: - Type Pill

    private func typePill(type: VehicleType, isActive: Bool, count: Int, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(DS.spring) {
                action()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: type.systemImage)
                    .font(.system(size: 17, weight: .semibold))
                Text("\(count)")
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background {
                if isActive {
                    Capsule().fill(type.color)
                }
            }
            .glassEffect(isActive ? Glass.clear : Glass.regular, in: .capsule)
            .foregroundStyle(isActive ? .white : .primary)
        }
        .frame(minHeight: DS.Size.minTapTarget)
        .sensoryFeedback(.selection, trigger: isActive)
        .accessibilityLabel("\(type.label)s on map, \(count)")
        .accessibilityValue(isActive ? "shown" : "hidden")
        .accessibilityHint("Shows or hides these vehicles on the map")
    }

    // MARK: - Favourite Pill

    private func favouritePill(fav: FavouriteLine, isSelected: Bool) -> some View {
        Button {
            withAnimation(DS.spring) {
                viewModel.toggleLine(fav.line)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: fav.type.systemImage)
                    .font(.system(size: 17, weight: .semibold))
                Text(fav.line)
                    .font(.system(size: 17, weight: .semibold))
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background {
                if isSelected {
                    Capsule().fill(fav.type.color)
                }
            }
            .glassEffect(isSelected ? Glass.clear : Glass.regular, in: .capsule)
            .foregroundStyle(isSelected ? .white : .primary)
        }
        .sensoryFeedback(.selection, trigger: isSelected)
        .contextMenu {
            Button(role: .destructive) {
                viewModel.removeFavourite(fav)
                viewModel.selectedLines.remove(fav.line)
            } label: {
                Label("Remove from Favourites", systemImage: "star.slash")
            }
        }
        .accessibilityLabel("\(fav.type.label) line \(fav.line)")
        .accessibilityValue(isSelected ? "selected" : "not selected")
    }

    // MARK: - Line Section

    private func lineSection(title: String, lines: [String], type: VehicleType) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack {
                Text(title.uppercased())
                    .font(.footnote.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(lines.count)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, DS.Spacing.gutter)

            LazyVStack(spacing: 0) {
                ForEach(lines, id: \.self) { line in
                    lineRow(line: line, type: type)
                    if line != lines.last {
                        Divider()
                            .padding(.leading, 20 + 48 + 14)
                    }
                }
            }
        }
        .padding(.bottom, DS.Spacing.lg)
    }

    // MARK: - Line Row

    private func lineRow(line: String, type: VehicleType) -> some View {
        let isSelected = viewModel.selectedLines.contains(line)
        let isFav = viewModel.favouritesStore.isFavourite(line: line, type: type)

        return HStack(spacing: 14) {
            Text(line)
                .font(.headline)
                .foregroundStyle(viewModel.textColor(forLine: line))
                .frame(width: 48, height: 36)
                .background(viewModel.color(forLine: line), in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
                .minimumScaleFactor(0.6)

            VStack(alignment: .leading, spacing: 3) {
                Text(type.label)
                    .font(.body)
                if isSelected {
                    Text("Selected")
                        .font(.subheadline)
                        .foregroundStyle(type.color)
                }
            }

            Spacer()

            Button {
                let fav = FavouriteLine(line: line, type: type)
                if isFav {
                    viewModel.removeFavourite(fav)
                } else {
                    viewModel.addFavourite(fav)
                }
            } label: {
                Image(systemName: isFav ? "star.fill" : "star")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(isFav ? .yellow : Color(.systemGray3))
                    .animation(DS.spring, value: isFav)
            }
            .buttonStyle(.plain)
            .frame(minWidth: DS.Size.minTapTarget, minHeight: DS.Size.minTapTarget)
            .accessibilityLabel(isFav ? "Remove from Favourites" : "Add to Favourites")

            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 24))
                .foregroundStyle(isSelected ? type.color : Color(.systemGray3))
        }
        .padding(.horizontal, DS.Spacing.gutter)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(DS.spring) {
                viewModel.toggleLine(line)
            }
        }
        .accessibilityLabel("\(type.label) line \(line)")
        .accessibilityValue(isSelected ? "selected" : "not selected")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Route Result Row (city-wide search)

private struct RouteResultRow: View {
    @Bindable var viewModel: MapViewModel
    let route: Route

    var body: some View {
        let isSelected = viewModel.selectedLines.contains(route.shortName)
        let vehicleType = route.type.vehicleType ?? .bus
        let tint = route.displayColor

        HStack(spacing: 14) {
            Text(route.shortName)
                .font(.headline)
                .foregroundStyle(route.displayTextColor)
                .frame(width: 48, height: 36)
                .background(tint, in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
                .minimumScaleFactor(0.6)

            VStack(alignment: .leading, spacing: 3) {
                Text(route.longName.isEmpty ? vehicleType.label : route.longName)
                    .font(.body)
                    .lineLimit(2)
                if isSelected {
                    Text("Selected")
                        .font(.subheadline)
                        .foregroundStyle(tint)
                }
            }

            Spacer()

            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 24))
                .foregroundStyle(isSelected ? tint : Color(.systemGray3))
        }
        .padding(.horizontal, DS.Spacing.gutter)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(DS.spring) {
                viewModel.toggleLine(route.shortName)
            }
        }
        .accessibilityLabel("\(vehicleType.label) line \(route.shortName)")
        .accessibilityValue(isSelected ? "selected" : "not selected")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Vehicle Sheet Content

private struct VehicleSheetContent: View {
    @Bindable var viewModel: MapViewModel
    let vehicle: Vehicle
    @State private var starScale: CGFloat = 1.0

    private var isFavourite: Bool {
        viewModel.favouritesStore.isFavourite(line: vehicle.line, type: vehicle.type)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Spacing.lg) {
                // Mini bar — always visible at collapsed
                vehicleMiniBar
                    .padding(.top, DS.Spacing.lg)

                // Route stops
                if !viewModel.activeRouteStops.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text("Route stops")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, DS.Spacing.gutter)

                        LazyVStack(spacing: 0) {
                            ForEach(viewModel.activeRouteStops) { stop in
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(vehicle.type.color)
                                        .frame(width: 10, height: 10)
                                    Text(stop.name)
                                        .font(.system(size: 17))
                                    Spacer()
                                }
                                .padding(.horizontal, DS.Spacing.gutter)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    viewModel.selectedStop = stop
                                    viewModel.selectedDetent = .medium
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel("Stop \(stop.name)")
                                .accessibilityAddTraits(.isButton)
                                if stop.id != viewModel.activeRouteStops.last?.id {
                                    Divider()
                                        .padding(.leading, 20 + 10 + 12)
                                }
                            }
                        }
                    }
                    .padding(.top, DS.Spacing.sm)
                }
            }
            .padding(.bottom, DS.Spacing.xl)
        }
    }

    // MARK: - Mini Bar

    private var vehicleMiniBar: some View {
        HStack(spacing: 12) {
            LineBadge(line: vehicle.line, type: vehicle.type)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(titleText)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                    if viewModel.isLoadingRoute {
                        ProgressView().controlSize(.mini)
                    }
                }
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    Text(subtitleText(at: context.date))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 8)

            // Favourite button
            Button {
                let fav = FavouriteLine(line: vehicle.line, type: vehicle.type)
                if isFavourite {
                    viewModel.removeFavourite(fav)
                } else {
                    viewModel.addFavourite(fav)
                }
                withAnimation(DS.spring) {
                    starScale = 1.3
                }
                withAnimation(DS.spring.delay(0.15)) {
                    starScale = 1.0
                }
            } label: {
                Image(systemName: isFavourite ? "star.fill" : "star")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isFavourite ? .yellow : .primary)
                    .scaleEffect(starScale)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: isFavourite)
            .accessibilityLabel(isFavourite ? "Remove from Favourites" : "Add to Favourites")

            // Close button
            Button {
                withAnimation(DS.springHeavy) {
                    viewModel.deselectVehicle()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, DS.Spacing.gutter)
    }

    /// Destination when known, otherwise the line.
    private var titleText: String {
        if let headsign = vehicle.headsign, !headsign.isEmpty { return headsign }
        return "Line \(vehicle.line)"
    }

    private func subtitleText(at now: Date) -> String {
        "\(vehicle.type.label) \u{00B7} vehicle \(vehicle.vehicleNumber) \u{00B7} updated \(relativeUpdated(at: now))"
    }

    private func relativeUpdated(at now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: vehicle.updatedAt, relativeTo: now)
    }

    // MARK: - Info Row

    private func infoRow(title: String, value: String, icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)
                Text(value)
                    .font(.body)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .fill(Color(.quaternarySystemFill))
        )
    }
}

// MARK: - Stop Sheet Content

private struct StopSheetContent: View {
    @Bindable var viewModel: MapViewModel
    let stop: Stop

    @State private var lines: [StopLine] = []
    @State private var allArrivals: [StopTime] = []
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var selectedLine: String?

    /// Arrivals that have not yet departed (more than ~1 minute past are dropped).
    private func upcomingArrivals(at now: Date) -> [StopTime] {
        allArrivals.filter { arrival in
            guard let date = arrival.arrivalDate else { return true }
            return date.timeIntervalSince(now) > -60
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Stop header
                HStack {
                    if viewModel.canReturnToVehicle {
                        Button {
                            viewModel.returnToVehicle()
                        } label: {
                            Image(systemName: "chevron.backward")
                                .font(.title3.weight(.semibold))
                                .frame(width: DS.Size.minTapTarget, height: DS.Size.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Back to vehicle")
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(stop.name)
                            .font(.title2.bold())
                        Text("Stop schedule")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        withAnimation(DS.springHeavy) {
                            viewModel.deselectStop()
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.gray, Color(.tertiarySystemFill))
                            .frame(width: DS.Size.minTapTarget, height: DS.Size.minTapTarget)
                    }
                    .accessibilityLabel("Close")
                }
                .padding(.horizontal, DS.Spacing.gutter)
                .padding(.top, DS.Spacing.lg)

                if isLoading {
                    stopSkeletonContent
                        .padding(.top, DS.Spacing.lg)
                } else if loadFailed {
                    ContentUnavailableView {
                        Label("Couldn't load arrivals", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("Check your connection and try again.")
                    } actions: {
                        Button("Try Again") {
                            Task {
                                isLoading = true
                                loadFailed = false
                                await loadData()
                            }
                        }
                    }
                    .padding(.top, 60)
                } else {
                    // Line filter pills
                    if !lines.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                Button {
                                    withAnimation(DS.spring) {
                                        selectedLine = nil
                                    }
                                } label: {
                                    Text("All")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selectedLine == nil ? .white : .secondary)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(
                                            selectedLine == nil ? VehicleType.busColor : VehicleType.busColor.opacity(0.12),
                                            in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                        )
                                        .frame(minHeight: DS.Size.minTapTarget)
                                        .contentShape(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("All lines")
                                .accessibilityValue(selectedLine == nil ? "selected" : "not selected")

                                ForEach(lines) { line in
                                    let isSelected = selectedLine == line.line
                                    let chipColor = line.displayColor
                                    Button {
                                        withAnimation(DS.spring) {
                                            selectedLine = isSelected ? nil : line.line
                                        }
                                    } label: {
                                        Text(line.line)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(isSelected ? viewModel.textColor(forLine: line.line) : chipColor)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(
                                                isSelected ? chipColor : chipColor.opacity(0.12),
                                                in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                            )
                                            .frame(minHeight: DS.Size.minTapTarget)
                                            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Line \(line.line)")
                                    .accessibilityValue(isSelected ? "selected" : "not selected")
                                }
                            }
                            .padding(.horizontal, DS.Spacing.gutter)
                        }
                        .padding(.top, DS.Spacing.sm)
                        .padding(.bottom, DS.Spacing.sm)
                    }

                    // Arrivals (re-evaluated every 30s so countdowns tick)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        arrivalsSection(now: context.date)
                    }
                }
            }
            .padding(.bottom, DS.Spacing.xl)
        }
        .task(id: stop.id) {
            isLoading = true
            loadFailed = false
            lines = []
            allArrivals = []
            selectedLine = nil
            await loadData()
            // Refresh every 60s while the sheet is visible; the task is cancelled when the view goes away.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if Task.isCancelled { break }
                await loadData()
            }
        }
    }

    // MARK: - Arrivals Section

    @ViewBuilder
    private func arrivalsSection(now: Date) -> some View {
        let upcoming = upcomingArrivals(at: now)
        let shown = selectedLine == nil ? upcoming : upcoming.filter { $0.line == selectedLine }

        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    if let selectedLine {
                        Text("ARRIVALS FOR \(selectedLine)")
                            .font(.footnote.weight(.semibold))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear") {
                            withAnimation(DS.spring) {
                                self.selectedLine = nil
                            }
                        }
                        .font(.subheadline)
                        .frame(minHeight: DS.Size.minTapTarget)
                        .contentShape(Rectangle())
                    } else {
                        Text("Upcoming arrivals")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, DS.Spacing.gutter)

                LazyVStack(spacing: 0) {
                    let live = viewModel.liveMatches(for: shown, stop: stop, now: now)
                    ForEach(shown) { arrival in
                        arrivalRow(arrival, now: now, live: live[arrival.id])
                        if arrival.id != shown.last?.id {
                            Divider()
                                .padding(.leading, 20 + 48 + 14)
                        }
                    }
                }
            }
        }

        if upcoming.isEmpty {
            ContentUnavailableView(
                "No Upcoming Arrivals",
                systemImage: "calendar.badge.exclamationmark",
                description: Text("No scheduled arrivals in the next 2 hours for this stop.")
            )
            .padding(.top, 60)
        } else if shown.isEmpty, let selectedLine {
            ContentUnavailableView(
                "No Arrivals for Line \(selectedLine)",
                systemImage: "bus",
                description: Text("No upcoming arrivals for this line. Try selecting a different line.")
            )
            .padding(.top, 60)
        }
    }

    // MARK: - Arrival Row

    @ViewBuilder
    private func arrivalRow(_ arrival: StopTime, now: Date, live: Vehicle?) -> some View {
        if let live {
            Button {
                viewModel.focusVehicle(live)
            } label: {
                arrivalRowContent(arrival, now: now, isLive: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows this vehicle on the map")
        } else {
            arrivalRowContent(arrival, now: now, isLive: false)
        }
    }

    private func arrivalRowContent(_ arrival: StopTime, now: Date, isLive: Bool) -> some View {
        let type = viewModel.vehicleType(forLine: arrival.line)
        let minutes = arrival.arrivalDate.map { Int($0.timeIntervalSince(now) / 60) }
        let showsClock = (minutes ?? 0) > 90
        return HStack(spacing: 12) {
            LineBadge(line: arrival.line, type: type)
                .frame(minWidth: 56)

            VStack(alignment: .leading, spacing: 2) {
                Text(arrival.headsign)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                if !showsClock {
                    HStack(spacing: 6) {
                        if isLive {
                            Circle().fill(Color.green).frame(width: 7, height: 7)
                            Text("Live \u{00B7} \(arrival.displayTime)")
                        } else {
                            Text(arrival.displayTime)
                        }
                    }
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                } else if isLive {
                    HStack(spacing: 6) {
                        Circle().fill(Color.green).frame(width: 7, height: 7)
                        Text("Live").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            if let minutes {
                Group {
                    if minutes <= 0 {
                        Text("Now").foregroundStyle(.green)
                    } else if minutes <= 90 {
                        Text("\(minutes) min")
                            .foregroundStyle(minutes <= 15 ? type.color : Color.secondary)
                    } else {
                        Text(arrival.displayTime).foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .frame(minWidth: 64, alignment: .trailing)
            }

            if isLive {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, DS.Spacing.gutter)
        .padding(.vertical, 12)
        .frame(minHeight: DS.Size.minTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Line \(arrival.line) to \(arrival.headsign)\(isLive ? ", live" : "")")
        .accessibilityValue(arrivalAccessibilityValue(arrival, now: now))
    }

    private func arrivalAccessibilityValue(_ arrival: StopTime, now: Date) -> String {
        guard let date = arrival.arrivalDate else { return arrival.displayTime }
        let totalMinutes = Int(date.timeIntervalSince(now) / 60)
        if totalMinutes <= 0 { return "arriving now" }
        if totalMinutes < 60 { return "in \(totalMinutes) minutes" }
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        return "in \(h) hour\(h > 1 ? "s" : "") \(m) minutes"
    }

    // MARK: - Skeleton

    private var stopSkeletonContent: some View {
        VStack(spacing: DS.Spacing.lg) {
            HStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { _ in
                    ShimmerBlock(width: 48, height: 36)
                }
                Spacer()
            }
            .padding(.horizontal, DS.Spacing.gutter)

            VStack(spacing: 14) {
                ForEach(0..<6, id: \.self) { _ in
                    HStack(spacing: 14) {
                        ShimmerBlock(width: 48, height: 36)
                        VStack(alignment: .leading, spacing: 8) {
                            ShimmerBlock(width: 140, height: 16)
                            ShimmerBlock(width: 60, height: 12)
                        }
                        Spacer()
                        ShimmerBlock(width: 50, height: 20)
                    }
                    .padding(.horizontal, DS.Spacing.gutter)
                }
            }
        }
    }

    // MARK: - Data Loading

    /// Loads lines and arrivals. A failed schedule request only shows the error state when there is nothing
    /// to display; a failed lines request still lets arrivals show.
    private func loadData() async {
        let stopId = stop.id
        async let fetchedLines = try? await ScheduleService.shared.getStopLines(stopId: stopId)
        async let fetchedSchedule = try? await ScheduleService.shared.getUpcomingArrivals(stopId: stopId, minutes: 120)

        let (linesResult, scheduleResult) = await (fetchedLines, fetchedSchedule)
        if Task.isCancelled { return }

        if let linesResult {
            var seenLines = Set<String>()
            lines = linesResult.filter { seenLines.insert($0.line).inserted }
        }

        if let scheduleResult {
            var seenTrips = Set<String>()
            let uniqueArrivals = scheduleResult
                .filter { seenTrips.insert($0.tripId).inserted }
                .prefix(30)
            allArrivals = Array(uniqueArrivals)
            loadFailed = false
            let soonLines = Set(allArrivals.filter { ($0.arrivalDate?.timeIntervalSinceNow ?? .infinity) <= 30 * 60 }.map(\.line))
            await viewModel.loadLiveContext(lines: soonLines)
        } else if allArrivals.isEmpty {
            loadFailed = true
        }
        isLoading = false
    }
}

// MARK: - Previews

#Preview("Default - Collapsed") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            BottomSheetContent(viewModel: MapViewModel())
                .presentationDetents([.height(SheetLayout.collapsedHeight), .medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .interactiveDismissDisabled()
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(44)
        }
}

#Preview("Default - Half") {
    let vm = MapViewModel()
    Color.clear
        .sheet(isPresented: .constant(true)) {
            BottomSheetContent(viewModel: vm)
                .presentationDetents([.height(SheetLayout.collapsedHeight), .medium, .large], selection: .constant(.medium))
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .interactiveDismissDisabled()
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(44)
        }
}

#Preview("Default - Full") {
    let vm = MapViewModel()
    Color.clear
        .sheet(isPresented: .constant(true)) {
            BottomSheetContent(viewModel: vm)
                .presentationDetents([.height(SheetLayout.collapsedHeight), .medium, .large], selection: .constant(.large))
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .interactiveDismissDisabled()
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(44)
        }
}
