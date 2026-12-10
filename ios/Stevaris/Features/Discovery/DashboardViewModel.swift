import Combine
import CoreLocation
import Foundation

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published private(set) var pins: [MapSitePin] = []
    @Published private(set) var recentChargePoints: [String] = []
    @Published private(set) var vehicleConnector: String?
    @Published private(set) var activeSession: ActiveSessionRef?
    @Published private(set) var isLoading = false
    @Published private(set) var hasMore = false
    @Published var availableOnly = false
    @Published var matchMyVehicle = false
    @Published var searchText = ""
    @Published var errorMessage: String?

    private let apiClient: APIClient
    private var nextCursor: String?
    /// Last area a load actually finished for. Used to skip a repeat fetch.
    private var loadedViewport: MapViewport?
    /// Last area the map asked for, including a request that was cancelled
    /// or failed. Try again uses this, because `loadedViewport` stays nil
    /// until a request succeeds.
    private var requestedViewport: MapViewport?
    private var requestGeneration = 0
    private var viewportTask: Task<Void, Never>?

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    var visiblePins: [MapSitePin] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return pins }
        return pins.filter { pin in
            pin.title.lowercased().contains(query)
                || pin.stations.contains { station in
                    station.chargePointIdentifier.lowercased().contains(query)
                        || (station.address ?? "").lowercased().contains(query)
                }
        }
    }

    func title(for chargePointIdentifier: String) -> String {
        let match = pins.flatMap(\.stations).first { $0.chargePointIdentifier == chargePointIdentifier }
        return match?.site?.name ?? match?.siteName ?? chargePointIdentifier
    }

    /// Account context. Failures here leave the map usable.
    func loadContext() async {
        activeSession = ActiveSessionStore.shared.load()
        async let sessionCall: Void = refreshActiveSession()
        async let historyCall: Void = refreshRecent()
        async let vehicleCall: Void = refreshVehicle()
        _ = await (sessionCall, historyCall, vehicleCall)
    }

    func scheduleLoad(_ viewport: MapViewport) {
        let quantized = viewport.quantized
        requestedViewport = quantized
        guard quantized != loadedViewport else { return }
        viewportTask?.cancel()
        viewportTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            await load(quantized, resetting: true)
        }
    }

    func reloadCurrentArea() async {
        guard let viewport = requestedViewport ?? loadedViewport else { return }
        loadedViewport = nil
        await load(viewport, resetting: true)
    }

    func loadMore() async {
        guard let loadedViewport, nextCursor != nil else { return }
        await load(loadedViewport, resetting: false)
    }

    func setAvailableOnly(_ enabled: Bool) async {
        guard availableOnly != enabled else { return }
        availableOnly = enabled
        await reloadCurrentArea()
    }

    func setMatchMyVehicle(_ enabled: Bool) async {
        guard matchMyVehicle != enabled else { return }
        matchMyVehicle = enabled
        await reloadCurrentArea()
    }

    private func load(_ viewport: MapViewport, resetting: Bool) async {
        requestGeneration += 1
        let generation = requestGeneration
        if resetting {
            isLoading = true
            errorMessage = nil
            nextCursor = nil
        }
        do {
            let page = try await apiClient.stations(
                bbox: viewport.query,
                connectorType: matchMyVehicle ? vehicleConnector : nil,
                availableOnly: availableOnly,
                cursor: resetting ? nil : nextCursor,
                limit: 50
            )
            guard generation == requestGeneration else { return }
            let merged = MapSiteGrouping.deduped(
                resetting ? page.items : stationsAlreadyLoaded() + page.items
            )
            pins = MapSiteGrouping.pins(from: merged)
            nextCursor = page.nextCursor
            hasMore = page.nextCursor != nil
            loadedViewport = viewport
            isLoading = false
        } catch {
            guard generation == requestGeneration else { return }
            // Moving the map cancels the previous bbox request. That is
            // expected, and URLSession reports it as "cancelled". A newer
            // load owns the screen, so this must not replace the list with
            // that word.
            if error.isDashboardCancellation {
                return
            }
            isLoading = false
            if resetting {
                errorMessage = "Couldn't load chargers in this area."
            }
        }
    }

    private func stationsAlreadyLoaded() -> [Station] {
        pins.flatMap(\.stations)
    }

    private func refreshActiveSession() async {
        do {
            let response = try await apiClient.activeSession()
            if response.active, let session = response.session, let chargePoint = session.chargePointIdentifier {
                let ref = ActiveSessionRef(
                    intentId: session.id,
                    chargePointIdentifier: chargePoint,
                    connectorId: session.connectorId
                )
                activeSession = ref
                ActiveSessionStore.shared.save(ref)
            } else {
                activeSession = nil
                ActiveSessionStore.shared.clear()
            }
        } catch {
            activeSession = ActiveSessionStore.shared.load()
        }
    }

    private func refreshRecent() async {
        do {
            let page = try await apiClient.chargingHistory(limit: 20)
            recentChargePoints = MapSiteGrouping.recentChargePoints(from: page.items)
        } catch {
            recentChargePoints = []
        }
    }

    private func refreshVehicle() async {
        do {
            let vehicles = try await apiClient.vehicles()
            vehicleConnector = (vehicles.first { $0.isDefault } ?? vehicles.first)?.connectorType
        } catch {
            vehicleConnector = nil
        }
    }
}

private extension Error {
    /// True when this load was aborted because a newer map area superseded it.
    var isDashboardCancellation: Bool {
        if self is CancellationError { return true }
        if let urlError = self as? URLError, urlError.code == .cancelled { return true }
        if case .transport(let underlying) = self as? APIError {
            return underlying.isDashboardCancellation
        }
        return false
    }
}
