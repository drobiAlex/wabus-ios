# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Run

- Open `WaBus.xcodeproj` in Xcode. No SPM dependencies or CocoaPods.
- iOS deployment target: 26.2, Swift 5
- Build: `xcodebuild -project WaBus.xcodeproj -scheme WaBus -sdk iphonesimulator build`
- Base URL is `https://api.wabus.online` for both debug and release (see `Config/AppConfig.swift`); commented-out local alternatives are kept there for development

## Remote build

Builds run on a Mac build box, as a separate macOS user, not on the VPS. The Mac builds what is pushed to it: the wrapper pushes the current branch into the Mac's bare repository, then the Mac checks it out detached and builds it. GitHub is not involved, so a branch does not need to be on GitHub to be built.

- `scripts/remote-build.sh build` — Debug build for the generic iOS Simulator; prints the errors and `BUILD SUCCEEDED`/`BUILD FAILED`
- `scripts/remote-build.sh status` — Mac checkout commit and last build result
- Not available yet: tests, screenshots, device runs.
- Commit first (uncommitted tracked changes are refused). Needs the SSH host alias `wabus-mac`.
- The SSH key is pinned to a forced command on the Mac; its source lives in the agent-ops repository (`mac/builder/wabus-remote`), not here. Only the verbs above are accepted. Do not ask to change or re-copy it.

## Architecture

SwiftUI iOS app for real-time Warsaw public transit (buses & trams) tracking. Uses MVVM with Swift concurrency (`actor`, `async/await`, `@Observable`).

### Data Flow

1. **App launch** → `GTFSSyncManager.syncIfNeeded()` downloads static GTFS data (routes, stops, calendars) via `/v1/sync` bulk endpoint. Runs in a background `Task` started from `MapViewModel.start()` (and again on return to foreground); it never blocks the UI, there is no loading screen. When it finishes, `MapViewModel.allRoutes` (city-wide bus/tram routes, natural-sorted) is reloaded; it is also loaded from the disk cache at startup via `loadCacheIfNeeded()`.
2. **Map display** → `MapViewModel` connects to WebSocket (`/v1/ws`) for real-time vehicle positions. Subscribes/unsubscribes to map tiles (zoom 14) as the user pans. Vehicles absent from a tile snapshot are removed, vehicles in unsubscribed tiles are dropped (except favourite/selected lines and the selected vehicle). There is no age-based pruning: the backend only sends an update when a vehicle moves, so a stationary bus must stay on the map.
3. **WebSocket messages** → `snapshot` (full tile data) and `delta` (incremental updates/removes) messages update the vehicle dictionary. Vehicles carry an optional server `bearing` (degrees clockwise from north); the map uses `vehicle.bearing ?? headings[key]`, where `headings` is the on-device fallback computed from position deltas. Selecting a line fetches its vehicles city-wide (`getVehicles(line:)`) and they are refreshed every 60s like favourites; selected lines are exempt from tile pruning.
4. **Schedules** → fetched on-demand per stop via `ScheduleService` with 5-min in-memory cache.

### Key Services (all singletons)

- **`GTFSSyncManager`** (actor) — Bulk GTFS sync with disk cache (`~/Library/Caches/WaBus/gtfs/*.json`), ETag/304 support, retry logic for 503 (server loading). Syncs if data >6h old.
- **`ScheduleService`** (actor) — On-demand stop schedule/lines queries with in-memory TTL cache (5 min schedules, 10 min lines).
- **`WaBusClient`** — HTTP client wrapping all REST endpoints. Shared `URLSession` with 30s timeout.
- **`WebSocketService`** (actor) — Tile-based vehicle subscriptions, auto-reconnect with exponential backoff (2s→30s), 25s ping keep-alive.
  - Connection state (`ConnectionState`): `.connecting` from the moment a socket is opened until the first inbound message arrives; only then `.connected` (and the backoff resets to 2s). `.disconnected` means a failure and a reconnect is scheduled. The initial UI state is `.connecting`.
  - Watchdog: if no inbound message (pong included) arrives for 60s, the connection is treated as dead and reconnected (all subscribed tiles are re-sent).
  - `forceReconnect()` tears down any current connection and reconnects immediately; `MapViewModel.appDidBecomeActive()` calls it when the app returns from background and the state is not `.connected` or no message arrived for >30s.
  - Logging: `os.Logger` category `WebSocket` (connects, errors, reconnect delays, watchdog, tile counts, decode failures).

### Location, Layout & Decoding

- **`LocationManager`** (`LocationManager.swift`, `@Observable @MainActor`, wraps `CLLocationManager`) — never prompts on its own. `ContentView.autoCenterAtLaunch()` runs once per launch: on first launch it requests when-in-use permission and centres on the first fix; when already authorised it centres at the street span (0.015°); when denied it does nothing (no alert). A fix more than 40 km from Warsaw centre keeps the default Warsaw start. The Locate Me button in `ContentView` calls `requestWhenInUse()` when status is `.notDetermined`, centers the map when authorized, and shows an alert with an "Open Settings" button when denied/restricted. `MapContentView` draws `UserAnnotation()`; default map controls are off (`.mapControls {}`) and a `MapCompass` sits under the Locate Me button, linked via a shared `@Namespace` map scope. Needs `NSLocationWhenInUseUsageDescription` (set via `INFOPLIST_KEY_` in the project file).
- **`SheetLayout.collapsedHeight`** (90, same file) is the single source for the collapsed sheet detent: used by `ContentView` detents, `MapViewModel.selectedDetent` and the map's bottom `safeAreaPadding`. Never hard-code `.height(90)`.
- **Tolerant date decoding** — `AppConfig.jsonDecoder` uses `.tolerantISO8601` (`SyncModels.swift`): ISO 8601 with or without fractional seconds, any number of fraction digits (the Go backend sends nanoseconds, which `.iso8601` rejects).
- **Lossy sync decoding** — `SyncResponse` decodes routes/stops element by element (bad elements are dropped and logged) and treats calendars/calendar_dates as optional (`[]` on failure). `GTFSCalendar`/`CalendarDate` accept both PascalCase and snake_case keys, so they have no memberwise init.
- **`RouteType.other`** (raw -1) is the fallback for any GTFS route_type besides tram (0) and bus (3); unknown raw values decode to it instead of throwing. Switches over `RouteType` must handle it.
- **One colour rule**: the vehicle type decides the colour everywhere: bus `Color.busTint` (WTP bus purple #880077), tram `Color.tramTint` (WTP tram red #B60000, both from the official GTFS route_color), grey for `.other`, dark grey `Color.mixedTint` for mixed clusters (`VehicleType.color`, `RouteType.color`); GTFS `route_color` is not used anywhere (markers, clusters, polylines, chips, sheet). Text on it is white. `MapViewModel.color(forLine:)` resolves line -> live vehicle type -> synced route type -> bus tint. The AccentColor asset stays the system blue (location dot, controls). Vehicle markers are a single Canvas (`VehicleAnnotationView`; capsule with the line number plus a separate arrowhead placed on the capsule outline by `BadgeGeometry.boundaryPoint`, none when the bearing is unknown; no label under the marker; the headsign lives in the selection sheet).
- **Search** (`DefaultSheetContent`): empty text lists live on-screen lines; non-empty text searches `allRoutes` (Lines) and `GTFSSyncManager.searchStops` (Stops, debounced 250 ms, min 2 chars, max 30).

### Map Performance

- Vehicle annotations capped at 150 (`maxAnnotations`). Priority given to selected/favourite lines.
- Grid-based clustering (10x10 grid over visible region) to reduce annotation count.
- Region changes debounced 300ms before updating tile subscriptions.

### Key Patterns

- JSON uses `snake_case` keys decoded via custom `CodingKeys` (not `.convertFromSnakeCase` strategy)
- `VehicleType` (live vehicles, as sent by the backend): `.bus = 1`, `.tram = 2`. `RouteType` (GTFS routes from `/v1/sync`) is different: `.tram = 0`, `.bus = 3`
- GTFS times can exceed 24:00 for overnight trips (e.g., "25:30:00" = 1:30 AM next day)
- Favourites stored in UserDefaults, GTFS metadata in UserDefaults keys: `gtfs_sync_version`, `gtfs_last_sync`, `gtfs_etag`

### API

Backend REST API at `/v1/` with endpoints for vehicles, routes (with shapes/stops), stops (with schedule/lines), and sync. WebSocket at `/v1/ws` using JSON envelope messages with `type` field (`subscribe`, `unsubscribe`, `ping` outbound; `snapshot`, `delta`, `pong` inbound).
