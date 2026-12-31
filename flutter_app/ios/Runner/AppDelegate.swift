import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// The 13 alternate launcher icon names declared in Info.plist under
  /// `CFBundleIcons.CFBundleAlternateIcons` (all catalog IDs except `vyn`).
  private static let alternateIconNames: Set<String> = [
    "classic", "official", "smilering", "gear", "wave", "vinyl", "lyrics",
    "duet", "kawarp", "fluent", "retro_disc", "retro_tape", "retro_meter",
  ]

  private var appIconChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "vyn/app_icon",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleAppIconCall(call, result: result)
    }
    appIconChannel = channel
  }

  private func handleAppIconCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getIcon":
      let current = UIApplication.shared.alternateIconName ?? "vyn"
      result(current)
    case "setIcon":
      guard
        let arguments = call.arguments as? [String: Any],
        let id = arguments["id"] as? String
      else {
        result(FlutterError(code: "INVALID_ICON", message: "Missing app icon id.", details: nil))
        return
      }
      let requestedName: String? = (id == "vyn") ? nil : id
      if let name = requestedName, !AppDelegate.alternateIconNames.contains(name) {
        result(FlutterError(code: "INVALID_ICON", message: "Unknown app icon id: \(id)", details: nil))
        return
      }
      guard UIApplication.shared.supportsAlternateIcons else {
        result(
          FlutterError(
            code: "UNSUPPORTED",
            message: "Alternate app icons are not supported on this device.",
            details: nil
          )
        )
        return
      }
      if UIApplication.shared.alternateIconName == requestedName {
        result(true)
        return
      }
      UIApplication.shared.setAlternateIconName(requestedName) { error in
        DispatchQueue.main.async {
          if let error = error {
            result(
              FlutterError(
                code: "FAILED",
                message: "Could not change the app icon: \(error.localizedDescription)",
                details: nil
              )
            )
            return
          }
          // Verify the applied icon matches the request before reporting success.
          result(UIApplication.shared.alternateIconName == requestedName)
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
