import SwiftUI

struct LoginView: View {
    @Environment(AccountStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var server = ""
    @State private var name = ""
    @State private var password = ""
    @State private var code = ""
    @State private var register = false
    @State private var reveal = false

    private enum Field { case server, username, password, invite }
    @FocusState private var focus: Field?

    private var username: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var invitation: String { code.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool {
        !username.isEmpty && !password.isEmpty && (!register || !invitation.isEmpty) &&
        (store.usesBundledService || !server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 9) {
                    Image("Brand").resizable().frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 10))
                    Text("海盐阅读").font(.system(size: 20, weight: .bold)).foregroundStyle(Color(rgb: 0x193651))
                    Spacer()
                    SheetCloseButton { dismiss() }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(register ? "创建账号" : "欢迎回来").font(.system(size: 24, weight: .bold))
                    Text(register ? "凭邀请码加入海盐阅读，开启阅读。" : "登录后同步书架、阅读进度和笔记。")
                        .font(.system(size: 15)).foregroundStyle(Glacier.detail)
                }.padding(.vertical, 5)
                if !store.usesBundledService {
                    field("服务地址", "layers") {
                        TextField("服务地址", text: $server, prompt: hint("https://example.org/enjoy-book")).keyboardType(.URL).textContentType(.URL)
                            .focused($focus, equals: .server).submitLabel(.next).onSubmit { focus = .username }
                    }
                }
                field("用户名", "user-round") {
                    TextField("用户名", text: $name, prompt: hint(register ? "3–24 位字母、数字或下划线" : "请输入用户名")).textContentType(.username)
                        .focused($focus, equals: .username).submitLabel(.next).onSubmit { focus = .password }
                }
                field("密码", "lock-keyhole") {
                    Group {
                        if reveal { TextField("密码", text: $password, prompt: hint(register ? "至少 8 位" : "请输入密码")) }
                        else { SecureField("密码", text: $password, prompt: hint(register ? "至少 8 位" : "请输入密码")) }
                    }.textContentType(register ? .newPassword : .password)
                        .focused($focus, equals: .password).submitLabel(register ? .next : .go)
                        .onSubmit { if register { focus = .invite } else { authenticate() } }
                    Button {
                        let editing = focus == .password
                        reveal.toggle()
                        if editing { Task { @MainActor in await Task.yield(); focus = .password } }
                    } label: {
                        Glyph(reveal ? "eye-off" : "eye").frame(width: 44, height: 44).contentShape(Rectangle())
                    }.padding(.trailing, -10)
                        .accessibilityLabel(reveal ? "隐藏密码" : "显示密码")
                }
                if register {
                    field("邀请码", "ticket") {
                        TextField("邀请码", text: $code, prompt: hint("请输入 24 位邀请码"))
                            .focused($focus, equals: .invite).submitLabel(.go).onSubmit { authenticate() }
                    }
                }
                if let message = store.message { Text(message).font(.footnote).foregroundStyle(Glacier.error) }
                Button(action: authenticate) {
                    HStack {
                        Text(register ? "注册并登录" : "登录").font(.system(size: 17, weight: .semibold))
                        if store.busy { ProgressView() } else { Glyph("arrow-right") }
                    }.frame(maxWidth: .infinity).frame(height: 54).icePill(true, radius: 16).contentShape(Rectangle())
                }.buttonStyle(.glacierSurface).disabled(!ready).opacity(ready ? 1 : 0.68)
                HStack(spacing: 6) {
                    Text(register ? "已有账号？" : "还没有账号？").foregroundStyle(Glacier.detail)
                    Button {
                        focus = nil
                        reveal = false
                        register.toggle()
                        store.message = nil
                    } label: {
                        Text(register ? "返回登录" : "使用邀请码注册").fontWeight(.semibold)
                            .foregroundStyle(Glacier.action).frame(minHeight: 44).contentShape(Rectangle())
                    }
                }.font(.system(size: 14)).frame(maxWidth: .infinity).padding(.vertical, -9)
                if !store.usesBundledService { Button { submit(nil) } label: { Text("游客浏览").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) } }
            }
            .buttonStyle(.glacier).padding(28).frame(maxWidth: 540)
        }
        .foregroundStyle(Glacier.title).textInputAutocapitalization(.never).autocorrectionDisabled()
        .presentationDetents([.height(store.usesBundledService ? (register ? 630 : 520) : (register ? 760 : 650)), .large])
        .presentationCornerRadius(26).presentationDragIndicator(.hidden)
        .presentationBackground {
            Color.clear.liquid(RoundedRectangle(cornerRadius: 26, style: .continuous)).ignoresSafeArea()
        }
        .disabled(store.busy).scrollDismissesKeyboard(.interactively)
        .onAppear { server = store.address; store.message = nil }
        .onChange(of: name) { store.message = nil }
        .onChange(of: password) { store.message = nil }
        .onChange(of: code) { store.message = nil }
        .onChange(of: server) { store.message = nil }
    }

    private func hint(_ value: String) -> Text {
        Text(value).foregroundColor(Glacier.muted)
    }

    private func field<Content: View>(_ label: String, _ icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(rgb: 0x36485E))
            HStack(spacing: 12) {
                Glyph(icon).foregroundStyle(Glacier.muted)
                content()
            }.font(.system(size: 16)).padding(.horizontal, 16).frame(height: 50)
            .background(Glacier.ice.opacity(0.36), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.78)))
        }
    }

    private func authenticate() {
        guard !store.busy, ready else { return }
        focus = nil
        var credentials = ["username": username, "password": password]
        if register { credentials["inviteCode"] = invitation }
        submit(credentials)
    }

    private func submit(_ credentials: [String: String]?) {
        if !store.usesBundledService { store.address = server.trimmingCharacters(in: .whitespacesAndNewlines) }
        Task { await store.connect(credentials: credentials) }
    }
}
