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
    let interactive: Bool
    let neutral: Bool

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
                if selected {
                    content.glassEffect(.regular.tint(Color(rgb: 0x7CC3FF).opacity(0.30)).interactive(interactive), in: shape)
                } else {
                    content.glassEffect(.regular.interactive(interactive), in: shape)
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
            .background {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(Glacier.ice.opacity(neutral ? 0 : (selected ? 0.62 : 0.18))))
                    .overlay(shape.strokeBorder(edge, lineWidth: 1.2))
                    .shadow(color: .black.opacity(0.09), radius: 8, y: 4)
            }
    }
}

extension View {
    func liquid<S: InsettableShape>(_ shape: S, selected: Bool = false, interactive: Bool = false, neutral: Bool = false) -> some View {
        modifier(LiquidSurface(shape: shape, selected: selected, interactive: interactive, neutral: neutral))
    }

    func icePill(_ selected: Bool, radius: CGFloat = 40) -> some View {
        foregroundStyle(selected ? Glacier.action : Glacier.body)
            .liquid(RoundedRectangle(cornerRadius: radius, style: .continuous), selected: selected, interactive: true)
    }

    @ViewBuilder func glassGroup(spacing: CGFloat) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else { self }
        #else
        self
        #endif
    }
}

struct Chip: View {
    let text: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 13, weight: selected ? .semibold : .regular))
                .padding(.horizontal, 9).frame(height: 32).icePill(selected)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SearchHeader: View {
    @Environment(AccountStore.self) private var store
    var library = false
    @FocusState private var editing: Bool
    var body: some View {
        @Bindable var model = store
        let query = library ? $model.libraryQuery : $model.query
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                Glyph("search", 17).foregroundStyle(Glacier.muted)
                TextField("搜索", text: query, prompt: Text("搜索书名、作者、标签").foregroundColor(Glacier.muted))
                    .focused($editing).onSubmit { editing = false }.submitLabel(.search).font(.system(size: 16))
                if !query.wrappedValue.isEmpty {
                    Button { query.wrappedValue = ""; editing = true } label: { Glyph("x", 16).frame(width: 32, height: 44).contentShape(Rectangle()) }.accessibilityLabel("清空")
                }
                if !library && !editing && query.wrappedValue.isEmpty {
                    Divider().frame(height: 16)
                    Button("书库") { store.select(1) }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Glacier.action)
                }
            }.padding(.horizontal, 16).frame(height: 44)
                .liquid(Capsule())
            Button { editing = false; store.select(3) } label: {
                if store.account == nil { Glyph("user-round", 21).frame(width: 40, height: 40).icePill(true) }
                else { ProfileFace(size: 40) }
            }.accessibilityLabel(store.account == nil ? "登录" : "我")
        }.glassGroup(spacing: 7).padding(.vertical, 8)
            .onDisappear { editing = false }
    }
}
