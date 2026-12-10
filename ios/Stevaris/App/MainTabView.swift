import SwiftUI

struct MainTabView: View {
    // Every tab root below defaults to a throwaway, unauthenticated
    // `APIClient()` if not given one explicitly (SwiftUI environment objects
    // aren't available inside `init`, so the views can't reach for
    // `authManager.apiClient` themselves) -- passing it here explicitly is
    // what actually wires these screens to the signed-in session instead of
    // silently failing every call with "session expired".
    @EnvironmentObject private var authManager: AuthManager
    /// Arrival Mode's geofence (geolocation-mapping plan §3 Phase 5) lives on
    /// `LocationManager`, not per-tab, so it can auto-surface regardless of
    /// which tab the driver is on when they physically arrive -- see
    /// `arrivalSheetBinding` below.
    @EnvironmentObject private var locationManager: LocationManager
    @State private var resumableSession: ActiveSessionRef?
    @State private var showResumeBanner = false
    @ObservedObject private var pushManager = PushManager.shared

    var body: some View {
        TabView {
            NavigationStack { DashboardHomeView(apiClient: authManager.apiClient) }
                .tabItem { Label("Discover", systemImage: "map.fill") }

            NavigationStack { HistoryView(apiClient: authManager.apiClient) }
                .tabItem { Label("Activity", systemImage: "clock.arrow.circlepath") }

            NavigationStack { WalletView(apiClient: authManager.apiClient) }
                .tabItem { Label("Wallet", systemImage: "creditcard.fill") }

            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
        .tint(AppTheme.Colors.brandPrimary)
        .onAppear {
            // Covers the app-was-killed-mid-charge case: `ActiveSessionStore`
            // only ever holds a pointer while `SessionViewModel` is actively
            // polling a non-terminal session, so a leftover value here means
            // exactly that -- ask before dropping the user back into it.
            // A notification tap already presents that same session; a second
            // sheet on top of it is the one SwiftUI will drop.
            resumableSession = ActiveSessionStore.shared.load()
            showResumeBanner = resumableSession != nil && pushManager.sessionOpenRequest == nil
        }
        .onChangeCompat(of: pushManager.sessionOpenRequest?.id) { newId in
            if newId != nil { showResumeBanner = false }
        }
        .sheet(item: $pushManager.sessionOpenRequest) { request in
            NavigationStack {
                OpenSessionView(request: request, apiClient: authManager.apiClient)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            // Close only this presentation. The launch-time
                            // sheet's Dismiss clears the local resume pointer;
                            // this one must not, or the driver would lose the
                            // session they just opened.
                            Button("Close") { pushManager.sessionOpenRequest = nil }
                        }
                    }
            }
        }
        .sheet(isPresented: $showResumeBanner) {
            if let ref = resumableSession {
                NavigationStack {
                    ResumeSessionView(ref: ref, apiClient: authManager.apiClient)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                // Explicitly clears the local resume pointer, not just
                                // the sheet -- without this, a session stuck waiting on
                                // a charger/OCPP acknowledgement that may never arrive
                                // (see reconciliation.py::sweep_expired_holds' doc
                                // comment -- it only covers PRE-handshake stale holds,
                                // nothing once a transaction is bound) would otherwise
                                // re-prompt on every single app launch forever. Money
                                // truth is unaffected either way -- this only stops the
                                // LOCAL "offer to resume" nag; the actual session (if
                                // genuinely still open server-side) remains reachable
                                // through History / Session Proof for ops to resolve.
                                Button("Dismiss") {
                                    ActiveSessionStore.shared.clear()
                                    showResumeBanner = false
                                }
                            }
                        }
                }
            }
        }
        // Auto-triggered by `LocationManager.didEnterRegion` once the
        // driver's `CLCircularRegion` (armed from `StationDetailView`'s
        // "Navigate" tap) fires -- surfaces the same `ArrivalModeView` the
        // driver could otherwise only reach manually from the station
        // detail screen. Presented app-wide (not scoped to the Discover
        // tab) since arrival can happen while any tab is on screen.
        .sheet(isPresented: arrivalSheetBinding) {
            if let station = locationManager.arrivedStation {
                NavigationStack {
                    ArrivalModeView(station: station)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Dismiss") { locationManager.dismissArrival() }
                            }
                        }
                }
            }
        }
    }

    private var arrivalSheetBinding: Binding<Bool> {
        Binding(
            get: { locationManager.arrivedStation != nil },
            set: { isPresented in
                if !isPresented { locationManager.dismissArrival() }
            }
        )
    }
}
