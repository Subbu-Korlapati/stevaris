import MapKit
import SwiftUI

struct DashboardHomeView: View {
    @EnvironmentObject private var locationManager: LocationManager
    @StateObject private var viewModel: DashboardViewModel
    @State private var cameraPosition = MapCameraPosition.region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 53.3498, longitude: -6.2603),
        span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
    ))
    @State private var visibleRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 53.3498, longitude: -6.2603),
        span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
    )
    @State private var selectedPin: MapSitePin?
    @State private var stationRoute: StationRoute?
    @State private var didCenterOnUser = false
    @State private var recenterWhenLocated = false
    @State private var isLocating = false
    @State private var locateMessage: String?

    /// About two kilometres across. The opening camera and the locate
    /// control both use this, so the first view is the driver and the
    /// chargers around them rather than a city-wide map.
    private static let nearbySpan = 0.02

    private let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
        _viewModel = StateObject(wrappedValue: DashboardViewModel(apiClient: apiClient))
    }

    var body: some View {
        Map(position: $cameraPosition) {
            UserAnnotation()
            ForEach(viewModel.visiblePins) { pin in
                Annotation("", coordinate: pin.coordinate) {
                    Button {
                        selectedPin = pin
                    } label: {
                        SiteMapPin(pin: pin)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(pin.displayTitle), \(pin.statusLine)")
                }
            }
        }
        .mapStyle(.standard)
        .overlay(alignment: .bottomTrailing) {
            locateControl
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle("Discover")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ScanChargerView(apiClient: apiClient)
                } label: {
                    Image(systemName: "qrcode.viewfinder")
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            dashboardChrome
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            placeList
        }
        .navigationDestination(item: $stationRoute) { route in
            StationDetailView(chargePointIdentifier: route.chargePointIdentifier, apiClient: apiClient)
        }
        .sheet(item: $selectedPin) { pin in
            SiteStallSheet(pin: pin) { chargePointIdentifier in
                selectedPin = nil
                stationRoute = StationRoute(chargePointIdentifier: chargePointIdentifier)
            }
            .presentationDetents([.medium, .large])
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            visibleRegion = context.region
            viewModel.scheduleLoad(MapViewport(region: context.region))
        }
        .task {
            locationManager.requestPermission()
            await viewModel.loadContext()
            centerOnUserIfNeeded()
        }
        .onChange(of: locationManager.currentCoordinate?.latitude) { _, _ in
            applyPendingUserCenter()
        }
        .onChange(of: locationManager.authorizationStatus) { _, status in
            guard recenterWhenLocated else { return }
            if status == .denied || status == .restricted {
                recenterWhenLocated = false
                isLocating = false
                locateMessage = Self.locationOffMessage
            }
        }
    }

    private var locateControl: some View {
        VStack(alignment: .trailing, spacing: AppTheme.Spacing.sm) {
            if let locateMessage {
                Text(locateMessage)
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textPrimary)
                    .padding(AppTheme.Spacing.sm)
                    .frame(maxWidth: 220, alignment: .leading)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
            }
            Button(action: locateUser) {
                Group {
                    if isLocating {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "location.fill")
                            .font(.system(size: 18, weight: .semibold))
                    }
                }
                .frame(width: 48, height: 48)
                .foregroundStyle(.white)
                .background(AppTheme.Colors.brandSecondary)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.22), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("My location")
        }
        .padding(AppTheme.Spacing.md)
    }

    private var dashboardChrome: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            HStack(spacing: AppTheme.Spacing.sm) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                TextField("Search place or charger", text: $viewModel.searchText)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { Task { await searchSubmitted() } }
            }
            .padding(AppTheme.Spacing.sm)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppTheme.Spacing.sm) {
                    filterChip("Available", selected: viewModel.availableOnly) {
                        Task { await viewModel.setAvailableOnly(!viewModel.availableOnly) }
                    }
                    if viewModel.vehicleConnector != nil {
                        filterChip("My vehicle", selected: viewModel.matchMyVehicle) {
                            Task { await viewModel.setMatchMyVehicle(!viewModel.matchMyVehicle) }
                        }
                    }
                }
            }

            if let session = viewModel.activeSession {
                NavigationLink {
                    ResumeSessionView(ref: session, apiClient: apiClient)
                } label: {
                    HStack {
                        Image(systemName: "bolt.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Charging now")
                                .font(AppTheme.Typography.headline)
                            Text(session.chargePointIdentifier)
                                .font(AppTheme.Typography.caption)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .foregroundStyle(.white)
                    .padding(AppTheme.Spacing.sm)
                    .background(AppTheme.Colors.brandPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
                }
            }
        }
        .padding(.horizontal, AppTheme.Spacing.md)
        .padding(.vertical, AppTheme.Spacing.sm)
        .background(.ultraThinMaterial)
    }

    private var placeList: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            if viewModel.isLoading && viewModel.visiblePins.isEmpty {
                ProgressView("Finding chargers")
                    .frame(maxWidth: .infinity)
            } else if let error = viewModel.errorMessage, viewModel.visiblePins.isEmpty {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
                    Text(error)
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.danger)
                    Button("Try again") { Task { await viewModel.reloadCurrentArea() } }
                        .buttonStyle(SecondaryButtonStyle())
                }
            } else if viewModel.visiblePins.isEmpty {
                Text("No chargers in this map area. Move the map or search a town.")
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        ForEach(viewModel.visiblePins) { pin in
                            Button { selectedPin = pin } label: {
                                SiteSummaryCard(pin: pin)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if viewModel.hasMore {
                    Button("More in this area") { Task { await viewModel.loadMore() } }
                        .font(AppTheme.Typography.caption)
                }
            }

            if !viewModel.recentChargePoints.isEmpty {
                Text("Recent")
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        ForEach(viewModel.recentChargePoints, id: \.self) { identifier in
                            Button {
                                stationRoute = StationRoute(chargePointIdentifier: identifier)
                            } label: {
                                Text(viewModel.title(for: identifier))
                                    .font(AppTheme.Typography.caption)
                                    .padding(.horizontal, AppTheme.Spacing.sm)
                                    .padding(.vertical, AppTheme.Spacing.xs)
                                    .background(AppTheme.Colors.surface)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(AppTheme.Spacing.md)
        .background(.ultraThinMaterial)
    }

    private func filterChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(AppTheme.Typography.caption)
                .padding(.horizontal, AppTheme.Spacing.sm)
                .padding(.vertical, AppTheme.Spacing.xs)
                .foregroundStyle(selected ? Color.white : AppTheme.Colors.textPrimary)
                .background(selected ? AppTheme.Colors.brandPrimary : AppTheme.Colors.surface)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private static let locationOffMessage = "Location is off. Turn it on to see chargers near you."

    private func centerOnUserIfNeeded() {
        guard !didCenterOnUser, let coordinate = locationManager.currentCoordinate else { return }
        didCenterOnUser = true
        showUser(at: coordinate)
    }

    /// Locate control. Uses the same `LocationManager` fix as the opening
    /// camera. A tap always recenters, including after the driver has panned away.
    private func locateUser() {
        locateMessage = nil
        switch locationManager.authorizationStatus {
        case .denied, .restricted:
            locateMessage = Self.locationOffMessage
        case .notDetermined:
            waitForUserLocation()
            locationManager.requestPermission()
        case .authorizedAlways, .authorizedWhenInUse:
            if let coordinate = locationManager.currentCoordinate {
                didCenterOnUser = true
                showUser(at: coordinate)
            } else {
                waitForUserLocation()
                locationManager.startUpdating()
            }
        @unknown default:
            waitForUserLocation()
            locationManager.requestPermission()
        }
    }

    private func waitForUserLocation() {
        recenterWhenLocated = true
        isLocating = true
        Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard recenterWhenLocated else { return }
            recenterWhenLocated = false
            isLocating = false
            locateMessage = "Couldn't find your location yet."
        }
    }

    private func applyPendingUserCenter() {
        guard let coordinate = locationManager.currentCoordinate else { return }
        guard recenterWhenLocated || !didCenterOnUser else { return }
        recenterWhenLocated = false
        isLocating = false
        didCenterOnUser = true
        locateMessage = nil
        showUser(at: coordinate)
    }

    private func showUser(at coordinate: CLLocationCoordinate2D) {
        let region = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: Self.nearbySpan, longitudeDelta: Self.nearbySpan)
        )
        visibleRegion = region
        withAnimation(.easeInOut(duration: 0.45)) {
            cameraPosition = .region(region)
        }
        viewModel.scheduleLoad(MapViewport.around(coordinate, delta: Self.nearbySpan / 2))
    }

    private func searchSubmitted() async {
        let query = viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = visibleRegion
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return }
        let coordinate: CLLocationCoordinate2D
        if #available(iOS 26.0, *) {
            coordinate = item.location.coordinate
        } else {
            coordinate = item.placemark.coordinate
        }
        let region = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
        )
        visibleRegion = region
        cameraPosition = .region(region)
        viewModel.scheduleLoad(MapViewport.around(coordinate))
    }
}

private struct StationRoute: Hashable {
    let chargePointIdentifier: String
}

private struct SiteMapPin: View {
    let pin: MapSitePin

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "bolt.circle.fill")
                .font(.title)
                .foregroundStyle(pin.pinAvailability.color)
                .background(Circle().fill(.white))
            if pin.stations.count > 1 {
                Text("\(pin.stations.count)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(4)
                    .background(Circle().fill(pin.pinAvailability.color))
                    .offset(x: 6, y: -6)
            }
        }
    }
}

private struct SiteSummaryCard: View {
    let pin: MapSitePin

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
            Text(pin.displayTitle)
                .font(AppTheme.Typography.headline)
                .foregroundStyle(AppTheme.Colors.textPrimary)
                .lineLimit(2)
            Text(pin.statusLine)
                .font(AppTheme.Typography.caption)
                .foregroundStyle(pin.pinAvailability.color)
            if let distance = pin.nearestDistanceKm {
                Text(String(format: "%.1f km", distance))
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
            }
        }
        .padding(AppTheme.Spacing.sm)
        .frame(width: 180, alignment: .leading)
        .cardStyle()
    }
}

private struct UnitKindTag: View {
    let kind: ChargerIdentity.UnitKind?

    var body: some View {
        Text(kind?.rawValue ?? "–")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(AppTheme.Colors.textPrimary)
            .frame(width: 28, height: 28)
            .background(AppTheme.Colors.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(AppTheme.Colors.textSecondary.opacity(0.4), lineWidth: 1)
            )
            .accessibilityLabel(kind?.title ?? "Unit")
    }
}

private struct SiteStallSheet: View {
    let pin: MapSitePin
    let openStation: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(pin.stations) { station in
                Button {
                    dismiss()
                    openStation(station.chargePointIdentifier)
                } label: {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        UnitKindTag(kind: ChargerIdentity.UnitKind.from(identifier: station.chargePointIdentifier, deploymentType: station.deploymentType))
                        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                            Text(station.displayStallName ?? ChargerIdentity.UnitKind.from(identifier: station.chargePointIdentifier, deploymentType: station.deploymentType)?.title ?? "Charger")
                                .font(AppTheme.Typography.headline)
                                .foregroundStyle(AppTheme.Colors.textPrimary)
                            Text(station.availability.label)
                                .font(AppTheme.Typography.caption)
                                .foregroundStyle(station.availability.color)
                            Text(station.chargePointIdentifier)
                                .font(AppTheme.Typography.caption)
                                .foregroundStyle(AppTheme.Colors.textSecondary)
                            if let power = station.maxPowerKw {
                                Text("\(Int(power)) kW")
                                    .font(AppTheme.Typography.caption)
                                    .foregroundStyle(AppTheme.Colors.textSecondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .navigationTitle(pin.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
