import GridBackCore
import SwiftUI

/// True when this process can call SwiftUI's Liquid Glass API.
enum GridBackGlassAvailability {
    static var current: Bool {
        if #available(macOS 26.0, *) {
            return true
        }
        return false
    }
}

extension View {
    /// Liquid Glass in `shape`, or the solid fill from `GridBackGlass` when
    /// Reduce Transparency is on or glass is unavailable.
    ///
    /// Borders and the focus ring are decorative and stay out of VoiceOver.
    /// The glass itself is the system effect behind this view's existing
    /// content, so it does not add an element of its own.
    ///
    /// Pass `interactive` for the search field. That is the system's hover
    /// and press, not a custom shader. The field stays an ordinary AppKit
    /// field, with vibrancy off, so the letters stay crisp.
    func gridBackGlass<S: InsettableShape>(
        in shape: S,
        interactive: Bool = false,
        focused: Bool = false
    ) -> some View {
        modifier(GridBackGlassModifier(shape: shape, interactive: interactive, focused: focused))
    }

    /// Groups the Liquid Glass shapes on one grid page. Several closed
    /// folders then share a backdrop sample instead of stacking extra blurs.
    /// App icons and labels inside the group stay ordinary views.
    @ViewBuilder
    func gridBackGlassGroup() -> some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer { self }
        } else {
            self
        }
    }
}

private struct GridBackGlassModifier<S: InsettableShape>: ViewModifier, Animatable {
    var shape: S
    var interactive: Bool
    var focused: Bool

    @Environment(\.ink) private var ink
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    /// The open folder's corner radius has to move with the 0.28s card animation.
    var animatableData: S.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    func body(content: Content) -> some View {
        let style = GridBackGlass.style(
            ink: ink,
            reduceTransparency: reduceTransparency,
            increaseContrast: contrast == .increased,
            liquidGlassAvailable: GridBackGlassAvailability.current
        )
        content
            .contentShape(shape)
            .background {
                if style.mode == .solid {
                    shape.fill(style.fill.color)
                        .accessibilityHidden(true)
                }
            }
            .modifier(
                GridBackLiquidGlass(
                    enabled: style.mode == .liquidGlass,
                    interactive: interactive,
                    shape: shape
                )
            )
            .overlay {
                if style.borderWidth > 0 {
                    shape
                        .strokeBorder(style.border.color, lineWidth: CGFloat(style.borderWidth))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if focused, style.focusRingWidth > 0 {
                    shape
                        .stroke(style.focusRing.color, lineWidth: CGFloat(style.focusRingWidth))
                        .padding(-3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// Native Liquid Glass. `#available` is the only gate.
///
/// Folder pods on one page share a `GlassEffectContainer` so several closed
/// folders do not each pay for a separate backdrop sample. Search, page
/// controls, and the open card stay in their own shapes.
private struct GridBackLiquidGlass<S: InsettableShape>: ViewModifier, Animatable {
    var enabled: Bool
    var interactive: Bool
    var shape: S

    var animatableData: S.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), enabled {
            let glass: Glass = interactive ? .regular.interactive() : .regular
            content.glassEffect(glass, in: shape)
        } else {
            content
        }
    }
}
