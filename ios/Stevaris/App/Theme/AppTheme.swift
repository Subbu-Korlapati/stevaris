import SwiftUI

/// Premium, energy-forward palette + type scale. Centralised so Feature
/// views never hardcode a `Color(...)`/`Font(...)` literal -- this is the
/// single place a rebrand or dark-mode tuning pass touches.
public enum AppTheme {
    public enum Colors {
        public static let brandPrimary = Color("BrandPrimary")
        public static let brandSecondary = Color("BrandSecondary")
        public static let background = Color("AppBackground")
        public static let surface = Color("Surface")
        public static let success = Color("StatusSuccess")
        public static let warning = Color("StatusWarning")
        public static let danger = Color("StatusDanger")
        public static let textPrimary = Color.primary
        public static let textSecondary = Color.secondary
    }

    public enum Spacing {
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 8
        public static let md: CGFloat = 16
        public static let lg: CGFloat = 24
        public static let xl: CGFloat = 32
    }

    public enum Radius {
        public static let card: CGFloat = 20
        public static let control: CGFloat = 14
        public static let pill: CGFloat = 999
    }

    public enum Typography {
        public static let largeTitle = Font.system(.largeTitle, design: .rounded, weight: .bold)
        public static let title = Font.system(.title2, design: .rounded, weight: .semibold)
        public static let headline = Font.system(.headline, design: .rounded)
        public static let body = Font.system(.body, design: .default)
        public static let caption = Font.system(.caption, design: .default)
        public static let monoNumeric = Font.system(.title, design: .monospaced).weight(.semibold)
    }
}

/// Reusable card container -- most screens (station detail, session status,
/// wallet rows) live inside one of these.
public struct CardBackground: ViewModifier {
    public func body(content: Content) -> some View {
        content
            .padding(AppTheme.Spacing.md)
            .background(AppTheme.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 12, x: 0, y: 4)
    }
}

public extension View {
    func cardStyle() -> some View { modifier(CardBackground()) }
}

/// iOS 16-compatible stand-in for `ContentUnavailableView` (iOS 17+) --
/// revisit once the deployment target moves past 16.
public struct EmptyStateView: View {
    let title: String
    let systemImage: String

    public init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    public var body: some View {
        VStack(spacing: AppTheme.Spacing.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 40))
                .foregroundStyle(AppTheme.Colors.textSecondary)
            Text(title)
                .font(AppTheme.Typography.headline)
                .foregroundStyle(AppTheme.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Primary call-to-action button style ("Start charging", "Pay & charge", ...).
public struct PrimaryButtonStyle: ButtonStyle {
    var isDestructive: Bool = false

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTheme.Typography.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(isDestructive ? AppTheme.Colors.danger : AppTheme.Colors.brandPrimary)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Secondary call-to-action ("Log in" on the welcome screen sitting under
/// the primary "Sign up" button) -- a neutral filled pill, same footprint
/// as `PrimaryButtonStyle` but without competing for attention.
public struct SecondaryButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTheme.Typography.headline)
            .foregroundStyle(AppTheme.Colors.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.gray.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// "Sign in with Google" button, sized to match `SignInWithAppleButton`
/// (50pt tall, same corner radius) since the two sit stacked in
/// `OnboardingRootView`. Google's brand guidelines call for a white/light
/// surface with a hairline border and dark text -- unlike Apple's button,
/// there's no first-party SwiftUI component, so this hand-rolls the shape
/// the SDK's own `GIDSignInButton` (a UIKit view) would otherwise render.
public struct GoogleButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTheme.Typography.headline)
            .foregroundStyle(AppTheme.Colors.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(AppTheme.Colors.surface)
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                    .strokeBorder(Color.gray.opacity(0.35), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
