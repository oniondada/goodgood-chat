import Security
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GoodGoodRecovery") else { return }
    FlutterMethodChannel(name: "goodgood/recovery", binaryMessenger: registrar.messenger())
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
            kSecAttrAccessible as String: kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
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
  }
}
