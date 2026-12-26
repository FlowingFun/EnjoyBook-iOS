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
    static let muted = Color(rgb: 0x858C96)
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

extension View {
    func icePill(_ selected: Bool, radius: CGFloat = 40) -> some View {
        self.foregroundStyle(selected ? Glacier.action : Glacier.body)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Glacier.ice) : AnyShapeStyle(Color.white.opacity(0.82)))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(.white.opacity(0.82), lineWidth: 1))
                    .shadow(color: Color(rgb: 0x3A73AF).opacity(selected ? 0.12 : 0.025), radius: selected ? 5 : 1, y: selected ? 3 : 1)
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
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
        }.buttonStyle(.plain)
    }
}

struct SearchHeader: View {
    @Environment(AccountStore.self) private var store
    @FocusState private var editing: Bool
    var body: some View {
        @Bindable var model = store
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                Glyph("search", 17).foregroundStyle(Glacier.muted)
                TextField("", text: $model.query, prompt: Text("搜索书名、作者、标签").foregroundColor(Glacier.muted))
                    .focused($editing).submitLabel(.search).font(.system(size: 16))
                if !store.query.isEmpty {
                    Button { store.query = "" } label: { Glyph("x", 16) }.accessibilityLabel("清空")
                }
                if store.tab == 0 && !editing && store.query.isEmpty {
                    Divider().frame(height: 16)
                    Button("书库") { store.select(1) }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Glacier.action)
                }
            }.padding(.horizontal, 16).frame(height: 44)
                .background(.white.opacity(0.80), in: Capsule())
                .overlay(Capsule().stroke(Color(rgb: 0xCBE2F7), lineWidth: 1))
            Button { editing = false; store.select(3) } label: {
                Glyph("user-round", 21).frame(width: 40, height: 40).icePill(true)
            }.accessibilityLabel(store.account == nil ? "登录" : "我")
        }.padding(.vertical, 10)
        .shadow(color: Color(rgb: 0x28527B).opacity(0.08), radius: 6, y: 3)
    }
}
