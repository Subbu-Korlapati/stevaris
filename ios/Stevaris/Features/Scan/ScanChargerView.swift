import AVFoundation
import Combine
import SwiftUI
import UIKit

/// Shared by the camera and manual-entry paths below: format-check
/// (`ChargerIdentity.looksValid`) then confirm the charger actually exists
/// via `GET /v1/stations/{cp}` before ever navigating into the session flow
/// -- a scanned/typed code that doesn't resolve is the "damaged/wrong QR"
/// case the plan's failure-state table calls out, not a crash.
@MainActor
final class ChargerResolveViewModel: ObservableObject {
    enum State: Equatable {
        case idle
        case resolving
        case resolved(Station)
        case invalidFormat(String)
        case notFound(String)
    }

    @Published private(set) var state: State = .idle
    private let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func resolve(_ rawValue: String) async {
        guard let (chargePointIdentifier, _) = ChargerIdentity.parse(scannedValue: rawValue) else {
            HapticManager.shared.error()
            state = .invalidFormat(rawValue)
            return
        }
        state = .resolving
        do {
            let station = try await apiClient.stationDetail(chargePointIdentifier: chargePointIdentifier)
            state = .resolved(station)
            HapticManager.shared.success()
        } catch {
            state = .notFound(chargePointIdentifier)
            HapticManager.shared.error()
        }
    }

    func reset() {
        state = .idle
    }
}

struct ScanChargerView: View {
    @StateObject private var viewModel: ChargerResolveViewModel
    /// Retained so the resolved `StationDetailView` below is started with
    /// the same authenticated client instead of falling back to its own
    /// unwired default.
    private let apiClient: APIClient
    @State private var manualIdentifier = ""
    @State private var cameraAuthorized = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @State private var cameraDenied = AVCaptureDevice.authorizationStatus(for: .video) == .denied

    init(apiClient: APIClient? = nil) {
        let client = apiClient ?? APIClient()
        self.apiClient = client
        _viewModel = StateObject(wrappedValue: ChargerResolveViewModel(apiClient: client))
    }

    var body: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            cameraSection
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))

            statusSection

            VStack(spacing: AppTheme.Spacing.sm) {
                TextField("Charger code (e.g. STV_CP1P)", text: $manualIdentifier)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                Button("Look up charger") {
                    Task { await viewModel.resolve(manualIdentifier) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(manualIdentifier.isEmpty)
            }

            if isUnresolved {
                Button("Report this code") { reportCode() }
                    .font(AppTheme.Typography.caption)
            }
        }
        .padding(AppTheme.Spacing.lg)
        .navigationTitle("Scan")
        // Declarative rather than an imperative push, so navigating back
        // from StationDetailView returns here with the scanner state reset.
        .navigationDestination(isPresented: Binding(
            get: { resolvedStation != nil },
            set: { if !$0 { viewModel.reset() } }
        )) {
            if let station = resolvedStation {
                StationDetailView(chargePointIdentifier: station.chargePointIdentifier, apiClient: apiClient)
            }
        }
        .task { await requestCameraPermissionIfNeeded() }
    }

    private var resolvedStation: Station? {
        if case .resolved(let station) = viewModel.state { return station }
        return nil
    }

    private var isUnresolved: Bool {
        switch viewModel.state {
        case .notFound, .invalidFormat: return true
        case .idle, .resolving, .resolved: return false
        }
    }

    @ViewBuilder
    private var cameraSection: some View {
        if cameraAuthorized {
            QRScannerView { scanned in
                manualIdentifier = scanned
                Task { await viewModel.resolve(scanned) }
            }
        } else {
            VStack(spacing: AppTheme.Spacing.sm) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 48))
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                Text(cameraDenied
                    ? "Camera access is off. Enable it in Settings, or enter the code below."
                    : "Point your camera at the charger's QR code.")
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                if cameraDenied {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(AppTheme.Typography.caption)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.Colors.surface)
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        switch viewModel.state {
        case .idle:
            EmptyView()
        case .resolving:
            ProgressView("Looking up charger…")
        case .resolved:
            EmptyView() // navigation fires immediately, see `resolvedStation`
        case .invalidFormat(let value):
            Text("\"\(value)\" doesn't look like a Stevaris charger code.")
                .font(AppTheme.Typography.caption)
                .foregroundStyle(AppTheme.Colors.danger)
        case .notFound(let identifier):
            Text("We couldn't find a charger matching \"\(identifier)\".")
                .font(AppTheme.Typography.caption)
                .foregroundStyle(AppTheme.Colors.danger)
        }
    }

    private func requestCameraPermissionIfNeeded() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraAuthorized = true
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            cameraAuthorized = granted
            cameraDenied = !granted
        default:
            cameraAuthorized = false
            cameraDenied = true
        }
    }

    /// No support-ticketing integration exists yet (tracked separately in
    /// the plan's §5 open decisions) -- a `mailto:` handoff is an honest,
    /// fully-functional fallback that doesn't pretend to hit a backend
    /// endpoint that isn't there.
    private func reportCode() {
        let code = manualIdentifier.isEmpty ? "unreadable/no code" : manualIdentifier
        let subject = "Charger QR code issue"
        let body = "Charger code: \(code)\n\nWhat's wrong with it: "
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "support@stevaris.app"
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body),
        ]
        if let url = components.url {
            UIApplication.shared.open(url)
        }
    }
}
