import Security
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    FlutterMethodChannel(name: "goodgood/recovery", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { call, result in
        let error = FlutterError(code: "storage", message: "Unavailable", details: nil)
        guard let args = call.arguments as? [String: Any], let slot = args["slot"] as? String,
              slot.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else {
          result(error)
          return
        }
        var query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrService as String: "goodgood.recovery.v1",
          kSecAttrAccount as String: slot,
          kSecUseDataProtectionKeychain as String: true,
          kSecAttrSynchronizable as String: false
        ]
        var status: OSStatus
        switch call.method {
        case "read":
          query[kSecReturnData as String] = true
          var item: CFTypeRef?
          status = SecItemCopyMatching(query as CFDictionary, &item)
          if status == errSecSuccess, let data = item as? Data {
            result(FlutterStandardTypedData(bytes: data))
            return
          }
          if status == errSecItemNotFound { result(nil); return }
          result(error)
          return
        case "clear":
          status = SecItemDelete(query as CFDictionary)
          if status == errSecItemNotFound { result(nil); return }
        case "write":
          guard let bytes = args["data"] as? FlutterStandardTypedData else { result(error); return }
          let values: [String: Any] = [
            kSecValueData as String: bytes.data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
          ]
          status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
          if status == errSecItemNotFound {
            query.merge(values) { _, new in new }
            status = SecItemAdd(query as CFDictionary, nil)
          }
        default:
          result(FlutterMethodNotImplemented)
          return
        }
        if status == errSecSuccess { result(nil) } else { result(error) }
      }
    super.awakeFromNib()
  }
}
