// ssh-otp-totp: Keychain に置いた TOTP シークレットから OTP を作る小さなヘルパー。
//
//   ssh-otp-totp add <account>            シークレットを tty から読み、確認後に Keychain へ保存
//   ssh-otp-totp delete <account>         Keychain から削除
//   ssh-otp-totp check <account>          登録の有無だけを調べる（シークレットは読まない）
//   ssh-otp-totp code <account> [label]   本人確認（Touch ID / パスワード）の後、現在の OTP を stdout に出す
//   ssh-otp-totp selftest                 RFC 6238 のテストベクタで計算を確かめる
//
// シークレットはこのプロセスの外（引数・環境変数・stdout・ファイル）には出さない。
// Keychain 項目はこのバイナリが作るので、ACL で信頼されるのはこのバイナリだけになる。
// `security find-generic-password -w` など別のプログラムから読もうとすると macOS が確認ダイアログを出す。

import CryptoKit
import Darwin
import Foundation
import LocalAuthentication
import Security

let service = "ssh-otp"
let digits = 6
let period: UInt64 = 30
let authTimeout = 60

enum Exit: Int32 {
    case ok = 0, failure = 1, usage = 2, notFound = 3, authDenied = 4, keychainDenied = 5
}

func fail(_ message: String, _ code: Exit) -> Never {
    FileHandle.standardError.write("ssh-otp-totp: \(message)\n".data(using: .utf8)!)
    exit(code.rawValue)
}

// MARK: - TOTP

func base32Decode(_ input: String) -> Data? {
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    var bits = 0, value = 0
    var out = Data()
    for ch in input {
        guard let idx = alphabet.firstIndex(of: ch) else { return nil }
        value = (value << 5) | idx
        bits += 5
        if bits >= 8 {
            out.append(UInt8((value >> (bits - 8)) & 0xff))
            bits -= 8
        }
    }
    return out.isEmpty ? nil : out
}

func totp(key: Data, time: UInt64, digits: Int) -> String {
    var counter = (time / period).bigEndian
    let msg = Data(bytes: &counter, count: 8)
    let mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: msg, using: SymmetricKey(data: key)))
    let offset = Int(mac[mac.count - 1] & 0x0f)
    let bin = (UInt32(mac[offset] & 0x7f) << 24) | (UInt32(mac[offset + 1]) << 16)
        | (UInt32(mac[offset + 2]) << 8) | UInt32(mac[offset + 3])
    var modulo: UInt32 = 1
    for _ in 0..<digits { modulo *= 10 }
    let s = String(bin % modulo)
    return String(repeating: "0", count: digits - s.count) + s
}

/// 周期の終わり間際なら次の周期まで待ち、送信中に失効しないようにする。
func currentCode(key: Data) -> String {
    let now = UInt64(Date().timeIntervalSince1970)
    let remaining = period - now % period
    if remaining <= 3 {
        FileHandle.standardError.write("ssh-otp: OTP の残り時間が短いため次の周期まで \(remaining) 秒待ちます\n".data(using: .utf8)!)
        sleep(UInt32(remaining))
    }
    return totp(key: key, time: UInt64(Date().timeIntervalSince1970), digits: digits)
}

/// 空白・ハイフン・パディングを除いた base32、または otpauth:// URI の secret を受け付ける。
func normalizeSecret(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.lowercased().hasPrefix("otpauth://"),
       let items = URLComponents(string: s)?.queryItems,
       let secret = items.first(where: { $0.name.lowercased() == "secret" })?.value {
        s = secret
    }
    return s.uppercased().filter { !" -=\t".contains($0) }
}

// MARK: - Keychain

func baseQuery(_ account: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: service,
     kSecAttrAccount as String: account]
}

func exists(_ account: String) -> Bool {
    var q = baseQuery(account)
    q[kSecReturnAttributes as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
}

func readSecret(_ account: String) -> Data {
    var q = baseQuery(account)
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &result)
    switch status {
    case errSecSuccess:
        guard let data = result as? Data else { fail("Keychain の値を読めませんでした", .failure) }
        return data
    case errSecItemNotFound:
        fail("Keychain に '\(account)' が登録されていません（ssh-otp --add \(account) で登録）", .notFound)
    case errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed:
        fail("Keychain へのアクセスが拒否されました (\(status))", .keychainDenied)
    default:
        fail("Keychain エラー: \(SecCopyErrorMessageString(status, nil) as String? ?? String(status))", .failure)
    }
}

func authenticate(reason: String) {
    let ctx = LAContext()
    var error: NSError?
    guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
        fail("本人確認を利用できません: \(error?.localizedDescription ?? "unknown")", .authDenied)
    }
    // ダイアログが別の画面やウィンドウの後ろに出ると、端末からは固まったように見える。
    // 何を待っているかを端末に出し、一定時間で打ち切って手入力に回す。
    FileHandle.standardError.write("ssh-otp: Touch ID（またはパスワード）で承認してください。ダイアログが見当たらない場合は他の画面を確認してください（\(authTimeout) 秒で手入力に切り替えます）\n".data(using: .utf8)!)
    let sem = DispatchSemaphore(value: 0)
    var ok = false
    var evalError: Error?
    ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, err in
        ok = success
        evalError = err
        sem.signal()
    }
    if sem.wait(timeout: .now() + .seconds(authTimeout)) == .timedOut {
        ctx.invalidate()
        fail("本人確認が \(authTimeout) 秒以内に完了しなかったため中止しました", .authDenied)
    }
    if !ok { fail("本人確認がキャンセルまたは拒否されました: \(evalError?.localizedDescription ?? "")", .authDenied) }
}

// MARK: - tty

func readHidden(_ prompt: String) -> String {
    var buf = [CChar](repeating: 0, count: 1024)
    guard readpassphrase(prompt, &buf, buf.count, RPP_REQUIRE_TTY) != nil else {
        fail("端末から入力を読めませんでした", .failure)
    }
    defer { memset_s(&buf, buf.count, 0, buf.count) }
    return String(cString: buf)
}

func readLineFromTTY(_ prompt: String) -> String {
    var buf = [CChar](repeating: 0, count: 64)
    guard readpassphrase(prompt, &buf, buf.count, RPP_REQUIRE_TTY | RPP_ECHO_ON) != nil else { return "" }
    return String(cString: buf)
}

// MARK: - commands

func cmdAdd(_ account: String) {
    if exists(account) {
        let ans = readLineFromTTY("'\(account)' は登録済みです。置き換えますか？ [y/N] ")
        guard ans.lowercased() == "y" else { fail("中止しました", .failure) }
    }
    let secret = normalizeSecret(readHidden("TOTP シークレット (base32 または otpauth:// URI、表示されません): "))
    guard let key = base32Decode(secret) else { fail("base32 として解釈できません", .usage) }
    let code = totp(key: key, time: UInt64(Date().timeIntervalSince1970), digits: digits)
    let ans = readLineFromTTY("現在のコードは \(code) です。Google Authenticator の表示と一致しますか？ [y/N] ")
    guard ans.lowercased() == "y" else { fail("保存しませんでした", .failure) }

    SecItemDelete(baseQuery(account) as CFDictionary)
    var q = baseQuery(account)
    q[kSecAttrLabel as String] = "ssh-otp: \(account)"
    q[kSecValueData as String] = secret.data(using: .utf8)!
    let status = SecItemAdd(q as CFDictionary, nil)
    guard status == errSecSuccess else {
        fail("保存に失敗しました: \(SecCopyErrorMessageString(status, nil) as String? ?? String(status))", .failure)
    }
    print("保存しました: service=\(service) account=\(account)")
}

func cmdDelete(_ account: String) {
    let status = SecItemDelete(baseQuery(account) as CFDictionary)
    switch status {
    case errSecSuccess: print("削除しました: \(account)")
    case errSecItemNotFound: fail("'\(account)' は登録されていません", .notFound)
    default: fail("削除に失敗しました (\(status))", .failure)
    }
}

func cmdCode(_ account: String, _ label: String) {
    guard exists(account) else {
        fail("Keychain に '\(account)' が登録されていません（ssh-otp --add \(account) で登録）", .notFound)
    }
    authenticate(reason: "\(label) の SSH ワンタイムパスワードを入力します")
    var raw = readSecret(account)
    defer { raw.resetBytes(in: 0..<raw.count) }
    guard let secret = String(data: raw, encoding: .utf8), let key = base32Decode(secret) else {
        fail("登録されたシークレットが壊れています", .failure)
    }
    print(currentCode(key: key))
}

func cmdSelftest() {
    let key = "12345678901234567890".data(using: .ascii)!
    let vectors: [(UInt64, String)] = [
        (59, "94287082"), (1111111109, "07081804"), (1111111111, "14050471"),
        (1234567890, "89005924"), (2000000000, "69279037"), (20000000000, "65353130"),
    ]
    var ok = true
    for (t, want) in vectors {
        let got = totp(key: key, time: t, digits: 8)
        if got != want { ok = false; print("FAIL t=\(t) got=\(got) want=\(want)") }
    }
    // base32("12345678901234567890") の往復
    if base32Decode(normalizeSecret("gezd gnbv-gy3t qojq gezd gnbv gy3t qojq")) != key { ok = false; print("FAIL base32") }
    if normalizeSecret("otpauth://totp/x?secret=abcd%20efgh&issuer=y") != "ABCDEFGH" { ok = false; print("FAIL uri") }
    print(ok ? "selftest ok" : "selftest FAILED")
    exit(ok ? 0 : 1)
}

let args = CommandLine.arguments
func validAccount(_ s: String) -> String {
    guard s.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else {
        fail("account 名は英数字と . _ - のみ使えます", .usage)
    }
    return s
}

switch (args.count > 1 ? args[1] : "", args.count) {
case ("add", 3): cmdAdd(validAccount(args[2]))
case ("delete", 3): cmdDelete(validAccount(args[2]))
case ("check", 3): exit(exists(validAccount(args[2])) ? 0 : Exit.notFound.rawValue)
case ("code", 3): cmdCode(validAccount(args[2]), args[2])
case ("code", 4): cmdCode(validAccount(args[2]), args[3])
case ("selftest", 2): cmdSelftest()
default:
    fail("usage: ssh-otp-totp {add|delete|check|code} <account> [label] | selftest", .usage)
}
