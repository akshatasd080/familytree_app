import Flutter
import Photos
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var downloadChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "com.imt.familytree_app/png_download",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "savePng" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let args = call.arguments as? [String: Any],
        let path = args["path"] as? String,
        !path.isEmpty
      else {
        result(
          FlutterError(
            code: "bad_args",
            message: "Missing image path",
            details: nil
          )
        )
        return
      }
      self?.savePng(path: path, result: result)
    }
    downloadChannel = channel
  }

  private func savePng(path: String, result: @escaping FlutterResult) {
    guard FileManager.default.fileExists(atPath: path) else {
      result(
        FlutterError(
          code: "missing_file",
          message: "Could not download the family tree",
          details: nil
        )
      )
      return
    }

    let url = URL(fileURLWithPath: path)
    let writeToPhotos = {
      PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
      }) { success, error in
        DispatchQueue.main.async {
          if success {
            result("Photos")
          } else {
            result(
              FlutterError(
                code: "save_failed",
                message: error?.localizedDescription ?? "Could not download the family tree",
                details: nil
              )
            )
          }
        }
      }
    }

    let handleStatus: (PHAuthorizationStatus) -> Void = { status in
      DispatchQueue.main.async {
        switch status {
        case .authorized, .limited:
          writeToPhotos()
        default:
          result(
            FlutterError(
              code: "permission_denied",
              message: "Allow Photos access to download the family tree",
              details: nil
            )
          )
        }
      }
    }

    if #available(iOS 14, *) {
      PHPhotoLibrary.requestAuthorization(for: .addOnly, handler: handleStatus)
    } else {
      PHPhotoLibrary.requestAuthorization(handleStatus)
    }
  }
}
