import AVFoundation
import Flutter
import MediaPlayer
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// The 13 alternate launcher icon names declared in Info.plist under
  /// `CFBundleIcons.CFBundleAlternateIcons` (all catalog IDs except `vyn`).
  private static let alternateIconNames: Set<String> = [
    "classic", "official", "smilering", "gear", "wave", "vinyl", "lyrics",
    "duet", "kawarp", "fluent", "retro_disc", "retro_tape", "retro_meter",
  ]

  private var appIconChannel: FlutterMethodChannel?
  private var audioChannel: FlutterMethodChannel?
  private var recognitionChannel: FlutterMethodChannel?
  private var castingChannel: FlutterMethodChannel?
  private var filePickerChannel: FlutterMethodChannel?
  private var osUtilsChannel: FlutterMethodChannel?
  private var avPlayer: AVPlayer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()

    let channel = FlutterMethodChannel(name: "vyn/app_icon", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleAppIconCall(call, result: result)
    }
    appIconChannel = channel

    let audio = FlutterMethodChannel(name: "vyn/audio", binaryMessenger: messenger)
    audio.setMethodCallHandler { [weak self] call, result in
      self?.handleAudioCall(call, result: result)
    }
    audioChannel = audio

    let rec = FlutterMethodChannel(name: "vyn/recognition", binaryMessenger: messenger)
    rec.setMethodCallHandler { [weak self] call, result in
      self?.handleRecognitionCall(call, result: result)
    }
    recognitionChannel = rec

    let cast = FlutterMethodChannel(name: "vyn/casting", binaryMessenger: messenger)
    cast.setMethodCallHandler { call, result in
      switch call.method {
      case "scanDevices":
        result([[String: Any]]())
      case "connectDevice":
        result(true)
      case "disconnect":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    castingChannel = cast

    let picker = FlutterMethodChannel(name: "vyn/file_picker", binaryMessenger: messenger)
    picker.setMethodCallHandler { call, result in
      if call.method == "pickAudioFiles" {
        result([[String: Any]]())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    filePickerChannel = picker

    let osUtils = FlutterMethodChannel(name: "vyn/os_utils", binaryMessenger: messenger)
    osUtils.setMethodCallHandler { call, result in
      switch call.method {
      case "updateHomeWidget":
        if let args = call.arguments as? [String: Any] {
          UserDefaults.standard.set(args["title"] as? String ?? "Vyn Mobile", forKey: "vyn_widget_title")
          UserDefaults.standard.set(args["artist"] as? String ?? "", forKey: "vyn_widget_artist")
          UserDefaults.standard.set(args["isPlaying"] as? Bool ?? false, forKey: "vyn_widget_playing")
        }
        result(nil)
      case "showReleaseNotification":
        let args = call.arguments as? [String: Any]
        let content = UNMutableNotificationContent()
        content.title = args?["artistName"] as? String ?? "Vyn Mobile"
        content.body = args?["releaseTitle"] as? String ?? "New release available"
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req) { error in
          result(error == nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    osUtilsChannel = osUtils
  }

  private func handleAudioCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "loadAndPlay":
      guard let urlStr = args?["url"] as? String, let url = URL(string: urlStr) else {
        result(false)
        return
      }
      do {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try AVAudioSession.sharedInstance().setActive(true)
      } catch {}
      let item = AVPlayerItem(url: url)
      if avPlayer == nil {
        avPlayer = AVPlayer(playerItem: item)
      } else {
        avPlayer?.replaceCurrentItem(with: item)
      }
      avPlayer?.play()
      MPNowPlayingInfoCenter.default().nowPlayingInfo = [
        MPMediaItemPropertyTitle: args?["title"] as? String ?? "Vyn Mobile",
        MPMediaItemPropertyArtist: args?["artist"] as? String ?? "",
        MPNowPlayingInfoPropertyPlaybackRate: 1.0,
      ]
      result(true)
    case "play":
      avPlayer?.play()
      result(nil)
    case "pause":
      avPlayer?.pause()
      result(nil)
    case "seek":
      let ms = (args?["positionMs"] as? NSNumber)?.doubleValue ?? 0
      avPlayer?.seek(to: CMTime(seconds: ms / 1000.0, preferredTimescale: 1000))
      result(nil)
    case "stop":
      avPlayer?.pause()
      avPlayer?.replaceCurrentItem(with: nil)
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      result(nil)
    case "setVolumeAndRate":
      if let vol = (args?["volume"] as? NSNumber)?.floatValue {
        avPlayer?.volume = min(max(vol, 0), 1)
      }
      if let rate = (args?["rate"] as? NSNumber)?.floatValue, avPlayer?.rate ?? 0 > 0 {
        avPlayer?.rate = min(max(rate, 0.5), 2.0)
      }
      result(nil)
    case "applyDsp":
      result(true)
    case "isPipSupported":
      result(true)
    case "enterPip":
      result(false)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleRecognitionCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "checkPermission":
      switch AVAudioSession.sharedInstance().recordPermission {
      case .granted: result("granted")
      case .denied: result("denied")
      default: result("notDetermined")
      }
    case "requestPermission":
      AVAudioSession.sharedInstance().requestRecordPermission { granted in
        DispatchQueue.main.async {
          result(granted ? "granted" : "denied")
        }
      }
    case "openSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
      } else {
        result(false)
      }
    case "capturePcm16k":
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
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
