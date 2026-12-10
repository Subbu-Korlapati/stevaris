import Combine
import SwiftUI

/// Optional, skippable vehicle profile list (`GET/POST/PATCH/DELETE
/// /v1/vehicles` -- app/services/vehicle_service.py). Purely for connector
/// compatibility / cable-reach guidance; nothing here is read by the
/// authorize/charge path, so an empty list is a fully supported, normal state.
@MainActor
final class VehiclesViewModel: ObservableObject {
    @Published var vehicles: [Vehicle] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            vehicles = try await apiClient.vehicles()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ vehicle: Vehicle) async {
        do {
            try await apiClient.deleteVehicle(id: vehicle.id)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setDefault(_ vehicle: Vehicle) async {
        guard !vehicle.isDefault else { return }
        do {
            _ = try await apiClient.updateVehicle(id: vehicle.id, isDefault: true)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct VehiclesView: View {
    @StateObject private var viewModel: VehiclesViewModel

    init(apiClient: APIClient? = nil) {
        _viewModel = StateObject(wrappedValue: VehiclesViewModel(apiClient: apiClient ?? APIClient()))
    }

    var body: some View {
        List {
            if let error = viewModel.errorMessage {
                Text(error).foregroundStyle(AppTheme.Colors.danger)
            }
            Section {
                ForEach(viewModel.vehicles) { vehicle in
                    NavigationLink {
                        VehicleFormView(apiClient: viewModel.apiClient, vehicle: vehicle) {
                            Task { await viewModel.load() }
                        }
                    } label: {
                        VehicleRow(vehicle: vehicle)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await viewModel.delete(vehicle) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        if !vehicle.isDefault {
                            Button {
                                Task { await viewModel.setDefault(vehicle) }
                            } label: {
                                Label("Make default", systemImage: "star.fill")
                            }
                            .tint(AppTheme.Colors.brandPrimary)
                        }
                    }
                }
            } footer: {
                Text("Optional -- only used to flag connector mismatches and suggest cable reach. You can skip this entirely and still charge normally.")
            }
        }
        .overlay {
            if viewModel.isLoading && viewModel.vehicles.isEmpty {
                ProgressView()
            } else if viewModel.vehicles.isEmpty && !viewModel.isLoading {
                EmptyStateView("No vehicles yet", systemImage: "car.fill")
            }
        }
        .navigationTitle("My vehicles")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    VehicleFormView(apiClient: viewModel.apiClient, vehicle: nil) {
                        Task { await viewModel.load() }
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
    }
}

private struct VehicleRow: View {
    let vehicle: Vehicle

    private var title: String {
        if let nickname = vehicle.nickname, !nickname.isEmpty { return nickname }
        let makeModel = [vehicle.make, vehicle.model].compactMap { $0 }.joined(separator: " ")
        return makeModel.isEmpty ? "Vehicle" : makeModel
    }

    var body: some View {
        HStack {
            Image(systemName: "car.side.fill")
                .foregroundStyle(AppTheme.Colors.brandPrimary)
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                Text(title).font(AppTheme.Typography.headline)
                HStack(spacing: AppTheme.Spacing.xs) {
                    if let connector = vehicle.connectorType {
                        Text(connector)
                    }
                    if let year = vehicle.modelYear {
                        Text("· \(String(year))")
                    }
                }
                .font(AppTheme.Typography.caption)
                .foregroundStyle(AppTheme.Colors.textSecondary)
            }
            Spacer()
            if vehicle.isDefault {
                Image(systemName: "star.fill")
                    .foregroundStyle(AppTheme.Colors.brandPrimary)
                    .accessibilityLabel("Default vehicle")
            }
        }
    }
}
