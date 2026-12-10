import MapKit
import SwiftUI

/// Scaffold for the map + nearby-list discovery screen (`GET /v1/stations`).
/// `ios-discovery` adds clustering, live-status colour coding, and filters;
/// this wires the real API call + navigation to station detail / scan.
struct DiscoverMapView: View {
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var locationManager: LocationManager
    @StateObject private var viewModel: DiscoverViewModel
    @State private var cameraPosition = MapCameraPosition.region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 53.3498, longitude: -6.2603), // Dublin
        span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)
    ))

    init(apiClient: APIClient? = nil) {
        _viewModel = StateObject(wrappedValue: DiscoverViewModel(apiClient: apiClient ?? APIClient()))
    }

    private var annotatedStations: [Station] {
        viewModel.stations.filter { $0.latitude != nil && $0.longitude != nil }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $cameraPosition) {
                ForEach(annotatedStations) { station in
                    Annotation(station.siteName ?? station.chargePointIdentifier, coordinate: CLLocationCoordinate2D(
                        latitude: station.latitude ?? 0, longitude: station.longitude ?? 0
                    )) {
                        NavigationLink {
                            StationDetailView(chargePointIdentifier: station.chargePointIdentifier, apiClient: authManager.apiClient)
                        } label: {
                            StationPin(status: station.liveStatus)
                        }
                    }
                }
            }
            .ignoresSafeArea(edges: .top)

            stationListCard
        }
        .navigationTitle("Discover")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { ScanChargerView(apiClient: authManager.apiClient) } label: {
                    Image(systemName: "qrcode.viewfinder")
                }
            }
        }
        .task {
            locationManager.requestPermission()
            await viewModel.loadStations(near: locationManager.currentCoordinate)
        }
    }

    private var stationListCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            if viewModel.isLoading {
                ProgressView().frame(maxWidth: .infinity)
            } else if let error = viewModel.errorMessage {
                Text(error).font(AppTheme.Typography.caption).foregroundStyle(AppTheme.Colors.danger)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        ForEach(viewModel.stations) { station in
                            NavigationLink {
                                StationDetailView(chargePointIdentifier: station.chargePointIdentifier, apiClient: authManager.apiClient)
                            } label: {
                                StationSummaryChip(station: station)
                            }
                        }
                    }
                    .padding(.horizontal, AppTheme.Spacing.md)
                }
            }
        }
        .padding(.vertical, AppTheme.Spacing.sm)
        .background(.ultraThinMaterial)
    }
}

private struct StationPin: View {
    let status: String

    var body: some View {
        Image(systemName: "bolt.circle.fill")
            .font(.title)
            .foregroundStyle(StationAvailability(liveStatus: status).color)
            .background(Circle().fill(.white))
    }
}

private struct StationSummaryChip: View {
    let station: Station

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
            Text(station.siteName ?? station.chargePointIdentifier)
                .font(AppTheme.Typography.headline)
                .foregroundStyle(AppTheme.Colors.textPrimary)
            if let distance = station.distanceKm {
                Text(String(format: "%.1f km away", distance))
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
            }
            let availability = StationAvailability(liveStatus: station.liveStatus)
            Label(availability.label, systemImage: "circle.fill")
                .labelStyle(.titleAndIcon)
                .font(AppTheme.Typography.caption)
                .foregroundStyle(availability.color)
                .imageScale(.small)
        }
        .padding(AppTheme.Spacing.sm)
        .frame(width: 160, alignment: .leading)
        .cardStyle()
    }
}
