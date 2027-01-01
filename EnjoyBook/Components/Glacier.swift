import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

enum Glacier {
    static let action = Color(rgb: 0x1855B0)
    static let ink = Color(rgb: 0x212832)
    static let title = Color(rgb: 0x1A2B40)
    static let body = Color(rgb: 0x49505A)
    static let muted = Color(rgb: 0x566477)
    static let error = Color(rgb: 0xA92934)
    static let detail = Color(rgb: 0x516679)
    static let nav = Color(rgb: 0x435267)
    static let track = Color(rgb: 0xE3EDF5)
    static let progress = LinearGradient(colors: [Color(rgb: 0x5288BA), Color(rgb: 0x366DA5)],
                                         startPoint: .top, endPoint: .bottom)
    static let ice = LinearGradient(stops: [
        .init(color: Color(rgb: 0xF9FDFF), location: 0),
        .init(color: Color(rgb: 0xE6F3FF), location: 0.55),
        .init(color: Color(rgb: 0xD2E6FF), location: 1)
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let background = LinearGradient(colors: [Color(rgb: 0xEAF3FA), Color(rgb: 0xF6F7F8), Color(rgb: 0xFAFAFB)],
                                           startPoint: .top, endPoint: .bottom)
}

struct Glyph: View {
    let name: String
    var size: CGFloat
    init(_ name: String, _ size: CGFloat = 19) { self.name = name; self.size = size }
    var body: some View {
        Image("eb-" + name).resizable().renderingMode(.template)
            .scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

// Observe the system press state, so a scroll, drag or cancelled tap releases
// the highlight without installing a competing gesture recognizer.
extension EnvironmentValues {
    @Entry var inkButtons = false
    @Entry var surfacePressed = false
}

private struct PressReflection<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = Color.white.opacity(scheme == .dark ? 0.14 : 0.34)
        shape.fill(LinearGradient(colors: [light, .clear, Color(rgb: 0x5AA8EB).opacity(0.13)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.78), .clear, .white.opacity(0.44)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct GlacierPressStyle: ButtonStyle {
    enum Kind { case control, surface, card }
    let kind: Kind
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.inkButtons) private var ink
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed && enabled
        // Native interactive material already tracks contact and release.
        // Never run a second spring over it, or allocate a blur for a tap.
        let native: Bool
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            native = kind == .surface && !still && !opaque && !ink
        } else { native = false }
        #else
        native = false
        #endif
        let moving = down && !still && !ink && !native
        let highlight = down && !opaque && !ink && !native
        let card = kind == .card
        let motion: Animation? = still || ink || native ? nil :
            (down ? .easeOut(duration: 0.075) : .spring(duration: 0.21, bounce: card ? 0 : 0.09))
        // Keep the reflection mounted. Interrupting a spring only changes
        // opacity and scale, never the number of layers in the label.
        return configuration.label
            .environment(\.surfacePressed, highlight && kind == .surface)
            .overlay {
                if kind != .surface {
                    PressReflection(shape: RoundedRectangle(cornerRadius: card ? 16 : 24, style: .continuous))
                        .opacity(highlight ? 1 : 0)
                }
            }
            .opacity(down && (opaque || ink) ? 0.68 : 1)
            .scaleEffect(moving ? (card ? 0.989 : 0.968) : 1)
            .animation(motion, value: down)
    }
}

extension ButtonStyle where Self == GlacierPressStyle {
    static var glacier: Self { Self(kind: .control) }
    static var glacierCard: Self { Self(kind: .card) }
    static var glacierSurface: Self { Self(kind: .surface) }
}

// Native toolbar buttons get their chrome and touch target from the bar.
struct SheetCloseButton: View {
    var inToolbar = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if inToolbar {
                Glyph("x", 18)
            } else {
                Glyph("x", 18)
                    .foregroundStyle(Glacier.detail)
                    .frame(width: 34, height: 34)
                    .background(Glacier.detail.opacity(0.07), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .accessibilityLabel("关闭")
    }
}

// Keep controls over live content so the system can sample the moving backdrop.
// On older OS versions use a translucent material with a light-catching edge.
private struct LiquidSurface<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let shape: S
    let selected: Bool
    @Environment(\.surfacePressed) private var pressed
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.isEnabled) private var enabled
    let neutral: Bool
    let interactive: Bool

    private var edge: LinearGradient {
        LinearGradient(colors: [.white.opacity(0.92), .white.opacity(0.12),
                                .white.opacity(0.62), .black.opacity(0.10)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    @ViewBuilder func body(content: Content) -> some View {
        if opaque {
            content.background(selected ? Color(rgb: 0xDDEEFF) : Color(uiColor: .secondarySystemBackground), in: shape)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26, *) {
                // One material per control. Never nest another glass button inside it.
                let glass = selected ? Glass.regular.tint(Color(rgb: 0x7CC3FF).opacity(0.30)) : .regular
                content.glassEffect(glass.interactive(interactive && enabled && !still), in: shape)
                    .overlay {
                        if still && pressed && interactive { PressReflection(shape: shape) }
                    }
            } else {
                fallback(content)
            }
            #else
            fallback(content)
            #endif
        }
    }

    private func fallback(_ content: Content) -> some View {
        content
            .overlay { if pressed && interactive { PressReflection(shape: shape) } }
            .background {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(Glacier.ice.opacity(neutral ? 0 : (selected ? 0.62 : 0.18))))
                    .overlay(shape.strokeBorder(edge, lineWidth: 1.2))
                    .shadow(color: .black.opacity(0.09), radius: 8, y: 4)
            }
    }
}

extension View {
    func liquid<S: InsettableShape>(_ shape: S, selected: Bool = false, neutral: Bool = false, interactive: Bool = false) -> some View {
        modifier(LiquidSurface(shape: shape, selected: selected, neutral: neutral, interactive: interactive))
    }

    func icePill(_ selected: Bool, radius: CGFloat = 40) -> some View {
        foregroundStyle(selected ? Glacier.action : Glacier.body)
            .liquid(RoundedRectangle(cornerRadius: radius, style: .continuous), selected: selected, interactive: true)
    }

}

struct CatalogSearchField: View {
    let prompt: String
    @Binding var query: String
    @FocusState private var editing: Bool

    var body: some View {
        HStack {
            Glyph("search", 17)
            TextField(prompt, text: $query, prompt: Text(prompt).foregroundColor(Glacier.muted))
                .focused($editing).onSubmit { remember(query.wrappedValue); editing = false }
                .font(.system(size: 16)).textFieldStyle(.plain).submitLabel(.search).autocorrectionDisabled().textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button { query = ""; editing = true } label: {
                    Glyph("x", 16).frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.glacier).accessibilityLabel("清空搜索")
            }
        }.foregroundStyle(Glacier.detail).padding(.leading, 16).padding(.trailing, query.isEmpty ? 16 : 4).frame(height: 44).liquid(Capsule())
        .onDisappear { editing = false }
    }
}

struct SearchHeader: View {
    @Environment(AccountStore.self) private var store
    @AppStorage("catalog.recent") private var recent = ""
    var library = false
    @FocusState private var editing: Bool
    var body: some View {
        @Bindable var model = store
        let query = library ? $model.libraryQuery : $model.query
        VStack(spacing: 0) {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                Glyph("search", 17).foregroundStyle(Glacier.muted)
                TextField("搜索", text: query, prompt: Text("搜索书名、作者、标签").foregroundColor(Glacier.muted))
                    .focused($editing).onSubmit { remember(query.wrappedValue); editing = false }.submitLabel(.search).autocorrectionDisabled().textInputAutocapitalization(.never).font(.system(size: 16))
                if !query.wrappedValue.isEmpty {
                    Button { query.wrappedValue = ""; editing = true } label: { Glyph("x", 16).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("清空搜索")
                }
                if !library && !editing && query.wrappedValue.isEmpty {
                    Divider().frame(height: 16)
                    Button { store.browse() } label: {
                        Text("书库").font(.system(size: 14, weight: .semibold)).foregroundStyle(Glacier.action)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                }
            }.padding(.leading, 16).padding(.trailing, 9).frame(height: 44)
                .liquid(Capsule())
            Button { editing = false; store.showProfile() } label: {
                Group {
                    if store.account == nil { Glyph("user-round", 21).frame(width: 40, height: 40).icePill(true) }
                    else { ProfileFace(size: 40) }
                }.frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(store.account == nil ? GlacierPressStyle.glacierSurface : .glacier).accessibilityLabel(store.account == nil ? "登录" : "我")
        }.buttonStyle(.glacier).padding(.vertical, 8)
            .onDisappear { editing = false }
        if editing && query.wrappedValue.isEmpty && !recent.isEmpty {
            HStack {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(recent.components(separatedBy: "\n"), id: \.self) { term in
                            Button { query.wrappedValue = term; editing = false } label: {
                                Text(term).font(.caption).padding(10).icePill(false)
                            }.buttonStyle(.glacier)
                        }
                    }
                }
                Button { recent = "" } label: { Glyph("x", 15).frame(width: 44, height: 44) }.accessibilityLabel("清空搜索历史")
            }
        }
        }
        .task(id: query.wrappedValue) {
            let term = query.wrappedValue
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { remember(term) }
        }
    }
    private func remember(_ input: String) {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, term.count < 80 else { return }
        let old = recent.components(separatedBy: "\n").filter { !$0.isEmpty && $0 != term }
        recent = ([term] + old.prefix(7)).joined(separator: "\n")
    }
}

// The full colored surface is also the button's hit region.
struct BrowseLibraryButton: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        Button { store.browse() } label: {
            HStack(spacing: 6) { Text("逛逛书库"); Glyph("arrow-right", 15) }
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 20).frame(height: 44).icePill(true).contentShape(Capsule())
        }.buttonStyle(.glacierSurface)
    }
}
