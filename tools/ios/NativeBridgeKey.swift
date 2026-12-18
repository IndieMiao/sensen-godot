// The loopback bridges' key (周瑜 on #1014): AppleSignIn, GoogleSignInIOS and GodotVoiceIOS serve only lines that end
// `|key=<this launch's key>`. Its own file since SEN-C-886: the dynamic farm package builds the voice bridge alone.
import Foundation
import Security

/// A key made once per launch and written to the app's Documents (Godot's user://, `.native_bridge_key`): only this
/// app can read it there, so a loopback request carrying it comes from this app's Godot.
enum NativeBridgeKey {
    static let value: String = {
        var b = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, b.count, &b)
        let key = b.map { String(format: "%02x", $0) }.joined()
        if let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let url = dir.appendingPathComponent(".native_bridge_key")
            try? Data(key.utf8).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        return key
    }()
    /// Whether a request line's last field is this launch's key.
    static func accepts(_ parts: [String]) -> Bool { parts.last == "key=" + value }
}
