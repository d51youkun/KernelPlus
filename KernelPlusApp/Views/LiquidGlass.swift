import SwiftUI

/// Liquid Glass surfaces, ChatGPT-for-iPad style. On iPadOS 26+ this
/// uses the real `glassEffect`; on older systems it falls back to a
/// thin material with a hairline border so the layout is identical.
/// Applied only to static chrome (composer, chips, sidebar controls) —
/// never to scrolling message content — so typing stays instant.
private struct GlassRounded: ViewModifier {
    var cornerRadius: CGFloat
    var interactive: Bool
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular,
                                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }
}

private struct GlassCapsule: ViewModifier {
    var interactive: Bool
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }
}

extension View {
    func liquidGlass(cornerRadius: CGFloat, interactive: Bool = false) -> some View {
        modifier(GlassRounded(cornerRadius: cornerRadius, interactive: interactive))
    }
    func liquidGlassCapsule(interactive: Bool = false) -> some View {
        modifier(GlassCapsule(interactive: interactive))
    }
}
