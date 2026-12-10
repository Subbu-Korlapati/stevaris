import Combine
import CoreLocation
import Foundation

@MainActor
final class DiscoverViewModel: ObservableObject {
    @Published var stations: [Station] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func loadStations(near coordinate: CLLocationCoordinate2D?) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let coord = coordinate.map { (lat: $0.latitude, lng: $0.longitude) }
            let page = try await apiClient.stations(near: coord)
            stations = page.items
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
