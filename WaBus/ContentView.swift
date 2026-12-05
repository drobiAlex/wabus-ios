//
//  ContentView.swift
//  WaBus
//
//  Created by Oleksandr Drobinin on 05/02/2026.
//

import MapKit
import SwiftUI
import UIKit

struct ContentView: View {
    @State private var viewModel = MapViewModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var wasInBackground = false

    @State private var location = LocationManager()
    @Namespace private var mapScope
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var pendingCenterOnUser = false
    @State private var showLocationAlert = false

    private static let streetSpan = MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)

    /// True when the visible map centre is (almost) on the user's position.
    private var isCenteredOnUser: Bool {
        guard let user = location.coordinate, let region = viewModel.visibleRegion else { return false }
        return abs(region.center.latitude - user.latitude) < region.span.latitudeDelta * 0.1
            && abs(region.center.longitude - user.longitude) < region.span.longitudeDelta * 0.1
    }

    var body: some View {
        ZStack {
            MapContentView(viewModel: viewModel, mapScope: mapScope)
                .safeAreaPadding(
                    .bottom,
                    horizontalSizeClass == .compact ? SheetLayout.collapsedHeight : 0
                )
        }
        .overlay(alignment: .topLeading) {
            ConnectionStatusView(state: viewModel.connectionState)
                .padding(.top, DS.Spacing.sm)
                .padding(.leading, DS.Spacing.md)
        }
        .overlay(alignment: .topTrailing) {
            VStack(spacing: DS.Spacing.sm) {
                locateMeButton
                MapCompass(scope: mapScope)
            }
            .padding(.top, DS.Spacing.sm)
            .padding(.trailing, DS.Spacing.md)
        }
        .mapScope(mapScope)
        .sheet(isPresented: .constant(true)) {
            BottomSheetContent(viewModel: viewModel)
                .presentationDetents(
                    [.height(SheetLayout.collapsedHeight), .medium, .large],
                    selection: $viewModel.selectedDetent
                )
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .interactiveDismissDisabled()
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(44)
                .alert("Location is off", isPresented: $showLocationAlert) {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Turn on location access for WaBus in Settings to see your position on the map.")
                }
        }
        .onChange(of: location.authorizationStatus) { _, _ in
            centerIfPending()
        }
        .onChange(of: location.coordinate?.latitude) { _, _ in
            centerIfPending()
        }
        .task {
            viewModel.start()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                wasInBackground = true
            } else if newPhase == .active && wasInBackground {
                wasInBackground = false
                viewModel.appDidBecomeActive()
            }
        }
    }

    private var locateMeButton: some View {
        Button(action: locateMeTapped) {
            Image(systemName: isCenteredOnUser ? "location.fill" : "location")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.blue)
                .frame(width: DS.Size.minTapTarget, height: DS.Size.minTapTarget)
                .background(Circle().fill(.ultraThinMaterial))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Locate me")
    }

    private func locateMeTapped() {
        switch location.authorizationStatus {
        case .notDetermined:
            pendingCenterOnUser = true
            location.requestWhenInUse()
        case .authorizedWhenInUse, .authorizedAlways:
            if location.coordinate != nil {
                centerOnUser()
            } else {
                pendingCenterOnUser = true
            }
        case .denied, .restricted:
            showLocationAlert = true
        @unknown default:
            showLocationAlert = true
        }
    }

    private func centerIfPending() {
        guard pendingCenterOnUser else { return }
        switch location.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            if location.coordinate != nil {
                pendingCenterOnUser = false
                centerOnUser()
            }
        case .denied, .restricted:
            pendingCenterOnUser = false
        default:
            break
        }
    }

    private func centerOnUser() {
        guard let coordinate = location.coordinate else { return }
        withAnimation(DS.spring) {
            viewModel.cameraPosition = .region(MKCoordinateRegion(center: coordinate, span: Self.streetSpan))
        }
    }
}

#Preview {
    ContentView()
}
