import SwiftUI

struct LoginView: View {
    @Environment(AccountStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var server = ""
    @State private var name = ""
    @State private var password = ""
    @State private var code = ""
    @State private var register = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://example.org/enjoy-book", text: $server)
                        .keyboardType(.URL).textContentType(.URL)
                } header: { Text("服务地址") }
                Section {
                    Picker("账号", selection: $register) {
                        Text("登录").tag(false)
                        Text("邀请注册").tag(true)
                    }.pickerStyle(.segmented)
                    TextField("用户名", text: $name).textContentType(.username)
                    SecureField("密码", text: $password)
                        .textContentType(register ? .newPassword : .password)
                    if register { TextField("一次性邀请码", text: $code) }
                } footer: {
                    if register { Text("用户名为 3–24 位英文字母、数字或下划线。密码至少 8 位，最多 72 字节。") }
                }
                if let message = store.message { Text(message).foregroundStyle(.red) }
                Button(register ? "注册并登录" : "登录") {
                    var credentials = ["username": name, "password": password]
                    if register { credentials["inviteCode"] = code }
                    submit(credentials)
                }.disabled(name.isEmpty || password.isEmpty || (register && code.isEmpty))
                Button("游客浏览") { submit(nil) }
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .navigationTitle("EnjoyBook")
            .toolbar { Button("关闭") { dismiss() } }
            .disabled(store.busy)
            .overlay { if store.busy { ProgressView() } }
            .onAppear { server = store.address; store.message = nil }
        }
    }

    private func submit(_ credentials: [String: String]?) {
        store.address = server
        Task { await store.connect(credentials: credentials) }
    }
}
