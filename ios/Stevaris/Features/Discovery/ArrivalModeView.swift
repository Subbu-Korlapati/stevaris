import SwiftUI

/// Maps `app/domain/enums.py::AmenityTag`'s fixed vocabulary to an icon +
/// display label. Kept in lockstep with the backend enum -- an unknown tag
/// (e.g. the backend adds a new one before the app ships support for it)
/// falls back to a generic pin rather than crashing or vanishing silently.
private enum AmenityDisplay {
    static let byTag: [String: (label: String, systemImage: String)] = [
        "restroom": ("Restroom", "toilet.fill"),
        "cafe": ("Cafe", "cup.and.saucer.fill"),
        "shopping": ("Shopping", "bag.fill"),
        "wifi": ("Wi-Fi", "wifi"),
        "covered": ("Covered", "umbrella.fill"),
        "24_7": ("Open 24/7", "clock.fill"),
        "well_lit": ("Well lit", "lightbulb.fill"),
        "cctv": ("CCTV", "video.fill"),
        "seating": ("Seating", "chair.fill"),
        "accessible": ("Accessible", "figure.roll"),
    ]

    static func label(for tag: String) -> String { byTag[tag]?.label ?? tag.capitalized }
    static func systemImage(for tag: String) -> String { byTag[tag]?.systemImage ?? "mappin.circle.fill" }
}

/// "Arrival Mode" (plan §6 Phase 2 `catalog-enrichment`) -- the richer,
/// photo-forward view of a station a driver sees while approaching a
/// charger: photos, amenities, opening hours, access notes, and the
/// system-computed Confidence Score. Pushed from `StationDetailView`;
/// reads the same already-fetched `Station`, no separate network call.
struct ArrivalModeView: View {
    let station: Station

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.lg) {
                if !station.photoUrls.isEmpty {
                    photoCarousel
                }

                VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                    Text(station.siteName ?? station.chargePointIdentifier)
                        .font(AppTheme.Typography.largeTitle)
                    if let address = station.address {
                        Text(address).foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                }

                confidenceBadge

                if !station.amenities.isEmpty {
                    amenitiesSection
                }

                if let hours = station.openingHours {
                    openingHoursSection(hours)
                }

                if let notes = station.accessNotes, !notes.isEmpty {
                    accessNotesSection(notes)
                }

                if station.photoUrls.isEmpty && station.amenities.isEmpty
                    && station.openingHours == nil && (station.accessNotes ?? "").isEmpty
                    && station.confidenceScore == nil {
                    EmptyStateView("No arrival details yet", systemImage: "photo.on.rectangle.angled")
                        .frame(height: 220)
                }
            }
            .padding(AppTheme.Spacing.lg)
        }
        .navigationTitle("Arrival info")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var photoCarousel: some View {
        TabView {
            ForEach(station.photoUrls, id: \.self) { url in
                AsyncImage(url: URL(string: url)) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        ZStack {
                            AppTheme.Colors.surface
                            Image(systemName: "photo.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(AppTheme.Colors.textSecondary)
                        }
                    default:
                        ZStack {
                            AppTheme.Colors.surface
                            ProgressView()
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
            }
        }
        .tabViewStyle(.page)
        .frame(height: 220)
    }

    /// Confidence Score is SYSTEM-computed (never operator-set) -- see
    /// app/services/catalog_confidence_service.py. `nil` means "not enough
    /// data yet" (below `catalog_confidence_min_sample`), which is rendered
    /// as a neutral state rather than a low score, since low sample size and
    /// low reliability are very different signals to a driver.
    private var confidenceBadge: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            Image(systemName: confidenceSystemImage)
                .foregroundStyle(confidenceColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(confidenceTitle).font(AppTheme.Typography.headline)
                if let sampleSize = station.confidenceSampleSize, sampleSize > 0 {
                    Text("Based on \(sampleSize) recent charge attempt\(sampleSize == 1 ? "" : "s")")
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                }
            }
            Spacer()
        }
        .cardStyle()
    }

    private var confidenceTitle: String {
        guard let score = station.confidenceScore else { return "Not enough data yet" }
        return "\(Int(score.rounded()))% reliable"
    }

    private var confidenceSystemImage: String {
        guard let score = station.confidenceScore else { return "questionmark.circle.fill" }
        if score >= 90 { return "checkmark.seal.fill" }
        if score >= 70 { return "exclamationmark.circle.fill" }
        return "xmark.octagon.fill"
    }

    private var confidenceColor: Color {
        guard let score = station.confidenceScore else { return AppTheme.Colors.textSecondary }
        if score >= 90 { return AppTheme.Colors.success }
        if score >= 70 { return AppTheme.Colors.warning }
        return AppTheme.Colors.danger
    }

    private var amenitiesSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            Text("Amenities").font(AppTheme.Typography.headline)
            AmenityFlowLayout(amenities: station.amenities)
        }
    }

    private func openingHoursSection(_ hours: OpeningHours) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            Text("Opening hours").font(AppTheme.Typography.headline)
            if hours.is24x7 {
                Label("Open 24/7", systemImage: "clock.fill")
                    .font(AppTheme.Typography.body)
            } else if hours.orderedHours.isEmpty {
                Text("Hours not available").foregroundStyle(AppTheme.Colors.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                    ForEach(hours.orderedHours, id: \.day) { entry in
                        HStack {
                            Text(entry.label).frame(width: 90, alignment: .leading)
                            Text(entry.value).foregroundStyle(AppTheme.Colors.textSecondary)
                        }
                        .font(AppTheme.Typography.caption)
                    }
                }
            }
        }
        .cardStyle()
    }

    private func accessNotesSection(_ notes: String) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            Text("Getting there").font(AppTheme.Typography.headline)
            Text(notes).font(AppTheme.Typography.body)
        }
        .cardStyle()
    }
}

/// Simple wrapping chip layout for amenity tags. Not using SwiftUI's
/// iOS 16-unavailable `Layout` protocol (that's iOS 16+ actually, but kept
/// simple/dependency-free here) -- a plain wrapping `HStack`-of-rows is
/// enough for a handful of chips and avoids a custom Layout implementation.
private struct AmenityFlowLayout: View {
    let amenities: [String]
    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(amenities, id: \.self) { tag in
                Label(AmenityDisplay.label(for: tag), systemImage: AmenityDisplay.systemImage(for: tag))
                    .font(AppTheme.Typography.caption)
                    .padding(.horizontal, AppTheme.Spacing.sm)
                    .padding(.vertical, 6)
                    .background(AppTheme.Colors.surface)
                    .clipShape(Capsule())
            }
        }
    }
}
