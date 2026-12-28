#!/bin/bash
# Launch the unmodified APIClient in fresh app processes against a loopback TLS fixture.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp=$(mktemp -d)
cd "$tmp"
device=''
pid=''
cleanup() {
    if [[ -n "$pid" ]]; then kill "$pid" || true; fi
    if [[ -n "$device" ]]; then
        xcrun simctl shutdown "$device" || true
        xcrun simctl delete "$device" || true
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT
runtime=$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys;print([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if ".iOS-" in r["identifier"]][-1])')
device=$(xcrun simctl create SessionFixture com.apple.CoreSimulator.SimDeviceType.iPhone-16 "$runtime")
xcrun simctl boot "$device"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -keyout ca.key -out ca.pem -subj '/CN=Local Session Test CA' -addext 'basicConstraints=critical,CA:TRUE' -addext 'keyUsage=critical,keyCertSign,cRLSign' -addext 'subjectKeyIdentifier=hash' 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj '/CN=localhost' 2>/dev/null
printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\nextendedKeyUsage=serverAuth\nkeyUsage=critical,digitalSignature,keyEncipherment\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid\nbasicConstraints=critical,CA:FALSE\n' > ext
openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out server.pem -days 1 -extfile ext
openssl x509 -in ca.pem -outform DER -out ca.cer
cat > fixture.py <<'PY'
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import ssl,secrets
prefix='/enjoy-reading/api/'
cookie='er15_session='+secrets.token_urlsafe(32)
class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if not self.path.startswith(prefix):return self.send_error(404)
        op=self.path[len(prefix):]
        if self.command!='GET':self.rfile.read(int(self.headers['Content-Length']))
        if op!='login' and self.headers.get('Cookie')!=cookie:return self.send_error(401)
        self.send_response(200)
        if op in ('login','state','logout'):
            ttl={'login':600,'state':2592000,'logout':0}[op]
            self.send_header('Set-Cookie',f'{cookie}; Path={prefix}; HttpOnly; Secure; SameSite=Strict; Max-Age={ttl}')
        self.send_header('Content-Type','application/json')
        self.send_header('Cache-Control','no-store')
        self.end_headers()
        self.wfile.write(b'{}')
    do_POST=do_PUT=do_GET
http=ThreadingHTTPServer(('127.0.0.1',18443),Fixture)
ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain('server.pem','server.key')
http.socket=ctx.wrap_socket(http.socket,server_side=True)
http.serve_forever()
PY
python3 fixture.py &
pid=$!
mkdir Probe.app
cat > Probe.swift <<'SWIFT'
import SwiftUI
@main struct Probe: App {
    var body: some Scene { WindowGroup { Text("Session test").task { await run() } } }
    func run() async {
        let step = ProcessInfo.processInfo.environment["STEP"]!
        let result = URL.documentsDirectory.appending(path: step)
        do {
            let api = try APIClient("https://localhost:18443/enjoy-book/")
            func verify(_ expected: Double) throws {
                guard let item = HTTPCookieStorage.shared.cookies(for: api.api)?.first(where: { $0.name == "er15_session" }),
                      item.isSecure, item.isHTTPOnly, !item.isSessionOnly,
                      let expires = item.expiresDate, abs(expires.timeIntervalSinceNow - expected) < 300,
                      !(HTTPCookieStorage.shared.cookies(for: api.site) ?? []).contains(where: { $0.name == item.name })
                else { throw ServiceError.corrupt }
            }
            let body = Data("{}".utf8)
            switch step {
            case "login","again":
                _ = try await api.data("login",method: "POST",body: body)
                try verify(600)
            case "restore","sync":
                try verify(600)
                if step == "restore" { _ = try await api.data("state") }
                else { _ = try await api.data("state",method: "PUT",body: body) }
                try verify(2592000)
            case "reopen","logout":
                try verify(2592000)
                _ = try await api.data("session")
                if step == "logout" {
                    _ = try await api.data("logout", method: "POST",body: body)
                    api.forgetSession()
                }
            default:
                do { _ = try await api.data("session"); throw ServiceError.corrupt }
                catch ServiceError.http(401) {}
            }
            try await Task.sleep(for: .seconds(2))
            try "pass".write(to: result, atomically: true, encoding: .utf8)
        } catch { try? error.localizedDescription.write(to: result, atomically: true, encoding: .utf8) }
    }
}
SWIFT
cat > Probe.app/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.enjoybook.sessiontest</string>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundleName</key><string>Probe</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>MinimumOSVersion</key><string>17.0</string>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PLIST
xcrun --sdk iphonesimulator swiftc -parse-as-library -swift-version 6 -target "$(uname -m)-apple-ios17.0-simulator" -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" "$root/EnjoyBook/Core/Models.swift" "$root/EnjoyBook/Core/APIClient.swift" Probe.swift -o Probe.app/Probe
codesign --force --sign - Probe.app
xcrun simctl bootstatus "$device" -b
xcrun simctl keychain "$device" add-root-cert "$tmp/ca.cer"
# Restart the disposable device so trustd reloads the test root before the first request.
xcrun simctl shutdown "$device"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b
bundle=app.enjoybook.sessiontest
xcrun simctl install "$device" Probe.app
folder="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents"
for step in login restore reopen again sync logout guest;do
    SIMCTL_CHILD_STEP="$step" xcrun simctl launch "$device" "$bundle"
    for i in {1..90};do if test -f "$folder/$step";then break;fi;sleep 1;done
    echo "$step $(cat "$folder/$step")"
    grep -qx pass "$folder/$step"
    xcrun simctl terminate "$device" "$bundle"
done
