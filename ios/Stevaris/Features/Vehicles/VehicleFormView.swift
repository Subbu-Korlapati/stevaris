import SwiftUI

/// AC-only launch scope (`Type1`/`Type2` -- see
/// app/services/vehicle_service.py::_AC_CONNECTOR_TYPES). Mirrors the
/// backend's validation client-side so a bad picker selection is never
/// even possible, rather than surfacing a 422 after the fact.
private let connectorTypes = ["Type1", "Type2"]
private let portLocations = [
    "front_left", "front_right", "rear_left", "rear_right", "rear_center", "other",
]

private func portLocationLabel(_ raw: String) -> String {
    raw.replacingOccurrences(of: "_", with: " ").capitalized
}

/// Add/edit a single vehicle. `vehicle == nil` is the "add" case; otherwise
/// this pre-fills from the existing row and PATCHes only what the backend
/// needs (see `VehicleUpdateRequest`, every field optional).
struct VehicleFormView: View {
    let apiClient: APIClient
    let vehicle: Vehicle?
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var nickname: String
    @State private var make: String
    @State private var model: String
    @State private var modelYearText: String
    @State private var connectorType: String
    @State private var maxAcKwText: String
    @State private var chargePortLocation: String?
    @State private var isDefault: Bool
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    init(apiClient: APIClient, vehicle: Vehicle?, onSaved: @escaping () -> Void) {
        self.apiClient = apiClient
        self.vehicle = vehicle
        self.onSaved = onSaved
        _nickname = State(initialValue: vehicle?.nickname ?? "")
        _make = State(initialValue: vehicle?.make ?? "")
        _model = State(initialValue: vehicle?.model ?? "")
        _modelYearText = State(initialValue: vehicle?.modelYear.map(String.init) ?? "")
        _connectorType = State(initialValue: vehicle?.connectorType ?? "Type2")
        _maxAcKwText = State(initialValue: vehicle?.maxAcKw.map { String($0) } ?? "")
        _chargePortLocation = State(initialValue: vehicle?.chargePortLocation)
        _isDefault = State(initialValue: vehicle?.isDefault ?? false)
    }

    var body: some View {
        Form {
            Section("About your vehicle") {
                TextField("Nickname (optional)", text: $nickname)
                TextField("Make (optional)", text: $make)
                TextField("Model (optional)", text: $model)
                TextField("Model year (optional)", text: $modelYearText)
                    .keyboardType(.numberPad)
            }

            Section {
                Picker("Connector type", selection: $connectorType) {
                    ForEach(connectorTypes, id: \.self) { Text($0) }
                }
                TextField("Onboard AC limit, kW (optional)", text: $maxAcKwText)
                    .keyboardType(.decimalPad)
                Picker("Charge port location (optional)", selection: $chargePortLocation) {
                    Text("Not set").tag(String?.none)
                    ForEach(portLocations, id: \.self) { location in
                        Text(portLocationLabel(location)).tag(String?.some(location))
                    }
                }
            } header: {
                Text("Charging")
            } footer: {
                Text("AC launch scope only supports Type 1 and Type 2 connectors.")
            }

            Section {
                Toggle("Default vehicle", isOn: $isDefault)
            } footer: {
                Text("Used to flag connector mismatches on station detail. Purely a guidance feature -- you can still charge with any vehicle.")
            }

            if let errorMessage {
                Text(errorMessage).foregroundStyle(AppTheme.Colors.danger)
            }

            Section {
                Button {
                    Task { await save() }
                } label: {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Text(vehicle == nil ? "Add vehicle" : "Save changes")
                    }
                }
                .disabled(isSubmitting)
            }
        }
        .navigationTitle(vehicle == nil ? "Add vehicle" : "Edit vehicle")
    }

    private func save() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        let modelYear = Int(modelYearText)
        let maxAcKw = Double(maxAcKwText)
        do {
            if let vehicle {
                _ = try await apiClient.updateVehicle(
                    id: vehicle.id,
                    nickname: nickname.isEmpty ? nil : nickname,
                    make: make.isEmpty ? nil : make,
                    model: model.isEmpty ? nil : model,
                    modelYear: modelYear,
                    connectorType: connectorType,
                    maxAcKw: maxAcKw,
                    chargePortLocation: chargePortLocation,
                    isDefault: isDefault
                )
            } else {
                _ = try await apiClient.addVehicle(
                    nickname: nickname.isEmpty ? nil : nickname,
                    make: make.isEmpty ? nil : make,
                    model: model.isEmpty ? nil : model,
                    modelYear: modelYear,
                    connectorType: connectorType,
                    maxAcKw: maxAcKw,
                    chargePortLocation: chargePortLocation,
                    isDefault: isDefault
                )
            }
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
