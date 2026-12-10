import Combine
import MapKit
import SwiftUI
import UIKit

@MainActor
final class StationDetailViewModel: ObservableObject {
    @Published var station: Station?
    @Published var isLoading = false
    @Published var errorMessage: String?
    /// Best-effort only -- an optional, skippable feature (vehicle profiles),
    /// so a failed/unauthenticated fetch here must never block the station
    /// detail screen itself. `nil` just means "no compatibility hint shown".
    @Published var defaultVehicle: Vehicle?

    private let apiClient: APIClient
    let chargePointIdentifier: String

    init(chargePointIdentifier: String, apiClient: APIClient) {
        self.chargePointIdentifier = chargePointIdentifier
        self.apiClient = apiClient
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            station = try await apiClient.stationDetail(chargePointIdentifier: chargePointIdentifier)
        } catch {
            errorMessage = error.localizedDescription
        }
        defaultVehicle = try? await apiClient.vehicles().first { $0.isDefault }
    }
}

/// `GET /v1/stations/{cp}` detail screen. Arrival Mode (photos/amenities/
/// opening-hours/access-notes/Confidence Score, `catalog-enrichment` Phase 2)
/// is a separate push (`ArrivalModeView`) rather than inlined here, so this
/// screen stays focused on "can I charge here, and how much" -- see
/// `arrivalModeSection` below for the entry point.
struct StationDetailView: View {
    @StateObject private var viewModel: StationDetailViewModel
    /// Retained (not just handed to the view model) so `EstimateView` below
    /// can be started with the same authenticated client instead of falling
    /// back to its own unwired default.
    private let apiClient: APIClient
    /// Drives Arrival Mode's geofence -- see `openInAppleMaps`/the Google
    /// Maps button below, the point where a driver signals "I'm heading
    /// there now".
    @EnvironmentObject private var locationManager: LocationManager
    /// Drives the "Navigate" confirmation dialog (`navigationOptionsButtons`
    /// below) -- shown before ever handing off to Maps, per the plan's
    /// requirement to surface the map-provider choice and the charger's
    /// current availability up front.
    @State private var showNavigationOptions = false
    /// Which connector the driver has picked, when this station has more
    /// than one (`connectorPicker` below) -- `nil` means "no explicit pick
    /// yet", which `selectedConnector` resolves to the first connector so
    /// single-connector stations (the common case) need no picker at all.
    /// Per-connector live status (payment.connector_status, migration
    /// 0029) is what makes picking meaningful: on a multi-connector
    /// charger, one busy connector must not hide/block the OTHERS that are
    /// genuinely free.
    @State private var selectedConnectorId: Int?
    /// Captured at the moment of the tap. The old `NavigationLink` rebuilt
    /// its destination from the live CTA, so once a session started the
    /// pushed screen could be swapped from the quote to a new resume view
    /// (or the other way) on the next parent redraw — tab switch and coming
    /// back from a notification both redraw this screen.
    @State private var sessionRoute: SessionRoute?

    init(chargePointIdentifier: String, apiClient: APIClient? = nil) {
        let client = apiClient ?? APIClient()
        self.apiClient = client
        _viewModel = StateObject(wrappedValue: StationDetailViewModel(
            chargePointIdentifier: chargePointIdentifier, apiClient: client
        ))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
                if let station = viewModel.station {
                    Text(station.displayStallName ?? station.siteName ?? station.chargePointIdentifier)
                        .font(AppTheme.Typography.largeTitle)
                    if let address = station.address {
                        Text(address).foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                    HStack {
                        let availability = StationAvailability(liveStatus: station.liveStatus)
                        Label(availability.label, systemImage: "bolt.fill")
                            .foregroundStyle(availability.color)
                        if let maxPower = station.maxPowerKw {
                            Label("\(Int(maxPower)) kW", systemImage: "gauge.with.needle")
                        }
                        Label("\(station.connectors.count) connector\(station.connectors.count == 1 ? "" : "s")",
                              systemImage: "cable.connector")
                    }
                    .font(AppTheme.Typography.caption)

                    if let vehicle = viewModel.defaultVehicle, connectorMismatch(station, vehicle) {
                        Label(
                            "This station's connectors may not match your \(vehicle.connectorType ?? "vehicle")'s connector -- double check before you drive over.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.warning)
                    }

                    connectorPicker(station)

                    if hasArrivalModeContent(station) {
                        arrivalModeSection(station)
                    }

                    if let tariff = station.tariff {
                        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                            Text("Pricing").font(AppTheme.Typography.headline)
                            Text("\(Money.format(Money.minorUnits(fromMajor: tariff.pricePerKwh, currency: tariff.currency), currency: tariff.currency))/kWh")
                            if tariff.sessionFeeCents > 0 {
                                Text("+ \(Money.format(tariff.sessionFeeCents, currency: tariff.currency)) session fee")
                                    .font(AppTheme.Typography.caption)
                                    .foregroundStyle(AppTheme.Colors.textSecondary)
                            }
                        }
                        .cardStyle()
                    }

                    HStack(spacing: AppTheme.Spacing.sm) {
                        // Gated on the SELECTED connector's own status when known
                        // (payment.connector_status, migration 0029), falling back
                        // to the coarser charge-point-level `liveStatus` only when
                        // that connector has never reported one of its own yet --
                        // see `connectorAvailability(for:station:)`. This is what
                        // lets a multi-connector station's OTHER, genuinely free
                        // connectors stay startable even while one is busy.
                        let currentConnector = selectedConnector(station)
                        let availability = connectorAvailability(for: currentConnector, station: station)
                        // This app's OWN most recent session ref, scoped to this
                        // EXACT charger+connector -- see `StationStartCTA`. A
                        // resumable/ownable session always takes priority over the
                        // raw live status -- otherwise a driver resuming (or, during
                        // a fresh Finishing wrap-up, restarting) their own charge
                        // could get wrongly blocked by their own "Charging"/
                        // "Finishing" status. ("Preparing" never blocks at all, for
                        // anyone -- see `StationAvailability.allowsNewSession`.)
                        let ownRef = resumableSessionRef(for: currentConnector?.connectorId)
                        let statusAt = connectorAvailabilityTimestamp(for: currentConnector, station: station)
                        let cta = StationStartCTA.resolve(
                            resumableRef: ownRef, availability: availability, statusAt: statusAt
                        )

                        Button {
                            switch cta {
                            case .viewActiveSession(let ref):
                                sessionRoute = SessionRoute(destination: .resume(ref))
                            case .startAnotherSession, .ordinary:
                                sessionRoute = SessionRoute(
                                    destination: .estimate(connectorId: currentConnector?.connectorId)
                                )
                            }
                        } label: {
                            Text(cta.label)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        // Belt & suspenders alongside the payment backend's own
                        // `_ensure_charger_available` guard (which would otherwise
                        // let a hold be placed only to fail the handshake moments
                        // later) -- a charger that's already occupied/reserved/
                        // faulted, and not this app's own session to reclaim, must
                        // never even look tappable as "Start charging".
                        .disabled(cta.isBlocked)
                        .opacity(cta.isBlocked ? 0.5 : 1)

                        Button {
                            HapticManager.shared.tap()
                            showNavigationOptions = true
                        } label: {
                            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                .font(AppTheme.Typography.headline)
                                .padding(16)
                        }
                        .buttonStyle(.bordered)
                        .disabled(station.latitude == nil || station.longitude == nil)
                    }
                } else if viewModel.isLoading {
                    ProgressView()
                } else if let error = viewModel.errorMessage {
                    Text(error).foregroundStyle(AppTheme.Colors.danger)
                }
            }
            .padding(AppTheme.Spacing.lg)
        }
        .navigationTitle("Station")
        .navigationDestination(item: $sessionRoute) { route in
            switch route.destination {
            case .resume(let ref):
                ResumeSessionView(ref: ref, apiClient: apiClient)
            case .estimate(let connectorId):
                EstimateView(
                    chargePointIdentifier: viewModel.chargePointIdentifier,
                    connectorId: connectorId,
                    apiClient: apiClient
                )
            }
        }
        .task { await viewModel.load() }
        .confirmationDialog(
            navigationDialogTitle,
            isPresented: $showNavigationOptions,
            titleVisibility: .visible
        ) {
            navigationOptionsButtons
        }
    }

    /// "Available now" / "In use" / etc, from the SAME live status the
    /// station header/map pin already show (`StationAvailability`) --
    /// surfaced again here since this dialog is the last thing a driver
    /// sees before committing to drive over.
    private var navigationDialogTitle: String {
        guard let station = viewModel.station else { return "Navigate" }
        let availability = StationAvailability(liveStatus: station.liveStatus)
        return "\(availability.label) -- choose a maps app"
    }

    @ViewBuilder
    private var navigationOptionsButtons: some View {
        if let station = viewModel.station {
            Button("Open in Apple Maps") {
                HapticManager.shared.select()
                openInAppleMaps(station)
            }
            if isGoogleMapsInstalled, let url = googleMapsURL(for: station) {
                Button("Open in Google Maps") {
                    HapticManager.shared.select()
                    startArrivalMonitoring(station)
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// Only worth a nav row once an operator has entered *something* --
    /// otherwise `ArrivalModeView` would just show its own empty state
    /// for no reason.
    private func hasArrivalModeContent(_ station: Station) -> Bool {
        !station.photoUrls.isEmpty || !station.amenities.isEmpty
            || station.openingHours != nil || !(station.accessNotes ?? "").isEmpty
            || station.confidenceScore != nil
    }

    private func arrivalModeSection(_ station: Station) -> some View {
        NavigationLink {
            ArrivalModeView(station: station)
        } label: {
            HStack {
                if let firstPhoto = station.photoUrls.first, let url = URL(string: firstPhoto) {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            AppTheme.Colors.surface
                        }
                    }
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
                } else {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 24))
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                        .frame(width: 56, height: 56)
                        .background(AppTheme.Colors.surface)
                        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Arrival info").font(AppTheme.Typography.headline)
                    if let score = station.confidenceScore {
                        Text("\(Int(score.rounded()))% reliable · photos, amenities & hours")
                            .font(AppTheme.Typography.caption)
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    } else {
                        Text("Photos, amenities & hours")
                            .font(AppTheme.Typography.caption)
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
            }
        }
        .buttonStyle(.plain)
        .cardStyle()
    }

    /// The connector to act on -- the driver's explicit pick
    /// (`selectedConnectorId`, set via `connectorChip` below) if one has
    /// been made, else the first connector (unchanged single-connector
    /// behaviour, and a sane default for a multi-connector station the
    /// driver hasn't picked from yet).
    private func selectedConnector(_ station: Station) -> StationConnector? {
        if let id = selectedConnectorId, let match = station.connectors.first(where: { $0.connectorId == id }) {
            return match
        }
        return station.connectors.first
    }

    /// A connector's OWN live status (payment.connector_status) wins
    /// whenever it's actually known; only falls back to the coarser
    /// charge-point-level `station.liveStatus` when that connector has
    /// never reported one of its own (`"unknown"`, the backend's default
    /// for an unreported connector -- see
    /// `routes_discovery.py::_with_connector_status`).
    private func connectorAvailability(for connector: StationConnector?, station: Station) -> StationAvailability {
        if let status = connector?.status, status.lowercased() != "unknown" {
            return StationAvailability(liveStatus: status)
        }
        return StationAvailability(liveStatus: station.liveStatus)
    }

    /// The timestamp behind WHICHEVER availability `connectorAvailability`
    /// just resolved -- always fetched from the SAME source (per-connector
    /// vs charge-point-level) so `StationStartCTA`'s staleness check is
    /// judging the age of the exact status string it's acting on, never a
    /// mismatched pair (e.g. a fresh connector status paired with a stale
    /// charge-point timestamp, or vice versa).
    private func connectorAvailabilityTimestamp(for connector: StationConnector?, station: Station) -> String? {
        if let status = connector?.status, status.lowercased() != "unknown" {
            return connector?.statusAt
        }
        return station.liveStatusAt
    }

    /// Only rendered for a genuinely multi-connector station -- a single
    /// connector has nothing to pick between, so this stays out of the way
    /// entirely (no picker, no extra tap) for the common case.
    @ViewBuilder
    private func connectorPicker(_ station: Station) -> some View {
        if station.connectors.count > 1 {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                Text("Choose a connector").font(AppTheme.Typography.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        ForEach(station.connectors, id: \.connectorId) { connector in
                            connectorChip(connector, station: station)
                        }
                    }
                }
            }
        }
    }

    private func connectorChip(_ connector: StationConnector, station: Station) -> some View {
        let effectiveSelectedId = selectedConnectorId ?? station.connectors.first?.connectorId
        let isSelected = connector.connectorId == effectiveSelectedId
        let availability = connectorAvailability(for: connector, station: station)
        return Button {
            HapticManager.shared.select()
            selectedConnectorId = connector.connectorId
        } label: {
            VStack(spacing: 4) {
                Text(connector.type ?? "Connector")
                    .font(AppTheme.Typography.caption)
                    .fontWeight(.semibold)
                Text(availability.label)
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(availability.color)
                if let power = connector.maxPowerKw {
                    Text("\(Int(power)) kW")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                }
            }
            .padding(AppTheme.Spacing.sm)
            .background(AppTheme.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                    .strokeBorder(isSelected ? AppTheme.Colors.brandPrimary : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }

    /// Reads freshly on every call, deliberately NOT an `@State` snapshot
    /// taken in `.onAppear` -- `NavigationStack` popping back to a previous screen
    /// does not reliably re-fire `.onAppear` on it in every SwiftUI/iOS
    /// version (a known, longstanding inconsistency), which made an
    /// `.onAppear`-refreshed `@State` version of this silently go stale
    /// exactly in the "start charging, tap back" repro this exists to fix.
    /// Reading straight from `ActiveSessionStore` here instead means the
    /// value is always current as of whenever `body` itself is next
    /// evaluated -- which SwiftUI must do to redraw this screen at all once
    /// it becomes visible again, `.onAppear` firing or not.
    ///
    /// Only treated as "resumable from THIS screen" if it's for the exact
    /// charger AND connector being viewed -- `ActiveSessionStore` is a
    /// single, app-wide pointer (one session at a time), so a driver
    /// looking at a DIFFERENT, unrelated charger must still see "Start
    /// charging" normally. A multi-connector station additionally needs the
    /// connector match so `StationStartCTA` reacts to the right connector's
    /// status, not merely any connector on the same charge point; a stored
    /// ref with no `connectorId` (older/legacy saves, or a flow that never
    /// pinned one) still matches permissively, same as before this field
    /// existed.
    private func resumableSessionRef(for connectorId: Int?) -> ActiveSessionRef? {
        guard let ref = ActiveSessionStore.shared.load(),
              ref.chargePointIdentifier == viewModel.chargePointIdentifier,
              ref.connectorId == nil || connectorId == nil || ref.connectorId == connectorId else {
            return nil
        }
        return ref
    }

    private func connectorMismatch(_ station: Station, _ vehicle: Vehicle) -> Bool {
        ConnectorCompatibility.isMismatched(
            vehicleConnectorType: vehicle.connectorType,
            stationConnectorTypes: station.connectors.map(\.type)
        )
    }

    /// "Navigate" deep-links to Apple Maps or Google Maps rather than
    /// embedding turn-by-turn directions in-app (README §5, key flow #2) --
    /// Stevaris only needs to get the driver to the charger, not replace
    /// Maps. The tap that opens the confirmation dialog above (and this
    /// confirmed choice within it) is also the clearest possible signal
    /// that the driver is now heading to THIS specific station, so it's
    /// the trigger point for Arrival Mode's geofence (geolocation-mapping
    /// plan §3 Phase 5) -- see `startArrivalMonitoring`, rather than arming
    /// a geofence for every station merely viewed on the map/detail screen.
    private func openInAppleMaps(_ station: Station) {
        guard let lat = station.latitude, let lng = station.longitude else { return }
        startArrivalMonitoring(station)
        let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        let mapItem: MKMapItem
        // `MKMapItem(location:address:)` replaced the `MKPlacemark`-based
        // initializer, but only from iOS 26 -- well past this app's (17.0)
        // deployment target, so this one genuinely needs the old API kept
        // as a live fallback rather than just a transitional shim.
        if #available(iOS 26.0, *) {
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            mapItem = MKMapItem(location: location, address: nil)
        } else {
            let placemark = MKPlacemark(coordinate: coordinate)
            mapItem = MKMapItem(placemark: placemark)
        }
        mapItem.name = station.siteName ?? station.chargePointIdentifier
        mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    /// Google Maps' own URL scheme (`comgooglemaps://`, declared under
    /// `LSApplicationQueriesSchemes` in Info.plist -- required for
    /// `canOpenURL`/`UIApplication.open` to work against a scheme this app
    /// doesn't itself register) -- see
    /// https://developers.google.com/maps/documentation/urls/ios-urlscheme.
    /// `nil` whenever the station has no coordinates, mirroring
    /// `openInAppleMaps`'s own guard.
    private func googleMapsURL(for station: Station) -> URL? {
        guard let lat = station.latitude, let lng = station.longitude else { return nil }
        var components = URLComponents(string: "comgooglemaps://")
        components?.queryItems = [
            URLQueryItem(name: "daddr", value: "\(lat),\(lng)"),
            URLQueryItem(name: "directionsmode", value: "driving"),
        ]
        return components?.url
    }

    /// Only offer Google Maps as an option when it's actually installed --
    /// otherwise `UIApplication.shared.open` on the bare scheme would just
    /// silently no-op (or, pre-iOS 15, bounce to the App Store), which reads
    /// as a broken button rather than "this option doesn't apply to you".
    private var isGoogleMapsInstalled: Bool {
        guard let url = URL(string: "comgooglemaps://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    /// Escalates to Always authorization (only meaningful once When-In-Use
    /// is already granted -- a no-op prompt-wise otherwise, see
    /// `LocationManager.requestAlwaysPermission`'s doc comment) and arms a
    /// single-station `CLCircularRegion` so `MainTabView`'s app-wide arrival
    /// banner can fire even if the driver isn't back on this screen by the
    /// time they arrive.
    private func startArrivalMonitoring(_ station: Station) {
        if locationManager.authorizationStatus == .authorizedWhenInUse {
            locationManager.requestAlwaysPermission()
        }
        locationManager.startMonitoringArrival(for: station)
    }
}

/// Frozen at tap time so a later CTA change (the button flipping from
/// "Start charging" to "View active session" once the hold is placed)
/// cannot rebuild the screen the driver is already looking at.
private struct SessionRoute: Hashable {
    enum Destination: Hashable {
        case estimate(connectorId: Int?)
        case resume(ActiveSessionRef)
    }

    let id = UUID()
    let destination: Destination
}
