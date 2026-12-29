import AVFoundation
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var mediaChannel: FlutterMethodChannel?
  private var currentImageUrl: String = ""
  private var currentArtwork: MPMediaItemArtwork?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    configureAudioSession()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MediaService") {
      let channel = FlutterMethodChannel(
        name: "com.mixferry.mixferry/media_service",
        binaryMessenger: registrar.messenger()
      )
      mediaChannel = channel
      setupRemoteCommands()
      channel.setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "update":
          let args = call.arguments as? [String: Any]
          let title = args?["title"] as? String ?? "Mixferry"
          let artist = args?["artist"] as? String ?? ""
          let album = args?["album"] as? String ?? ""
          let imageUrl = args?["imageUrl"] as? String ?? ""
          let playing = args?["playing"] as? Bool ?? false
          self?.updateNowPlaying(
            title: title,
            artist: artist,
            album: album,
            imageUrl: imageUrl,
            playing: playing
          )
          result(nil)
        case "stop":
          self?.currentImageUrl = ""
          self?.currentArtwork = nil
          MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func configureAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .default, options: [])
      try session.setActive(true)
    } catch {
      print("AudioSession error: \(error)")
    }
  }

  private func setupRemoteCommands() {
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.isEnabled = true
    center.pauseCommand.isEnabled = true
    center.togglePlayPauseCommand.isEnabled = true
    center.nextTrackCommand.isEnabled = true
    center.previousTrackCommand.isEnabled = true

    center.playCommand.addTarget { [weak self] _ in
      self?.mediaChannel?.invokeMethod("onAction", arguments: "play")
      return .success
    }
    center.pauseCommand.addTarget { [weak self] _ in
      self?.mediaChannel?.invokeMethod("onAction", arguments: "pause")
      return .success
    }
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.mediaChannel?.invokeMethod("onAction", arguments: "toggle")
      return .success
    }
    center.nextTrackCommand.addTarget { [weak self] _ in
      self?.mediaChannel?.invokeMethod("onAction", arguments: "next")
      return .success
    }
    center.previousTrackCommand.addTarget { [weak self] _ in
      self?.mediaChannel?.invokeMethod("onAction", arguments: "previous")
      return .success
    }
  }

  private func updateNowPlaying(
    title: String,
    artist: String,
    album: String,
    imageUrl: String,
    playing: Bool
  ) {
    configureAudioSession()

    if imageUrl != currentImageUrl {
      currentImageUrl = imageUrl
      currentArtwork = nil
      if let url = URL(string: imageUrl), !imageUrl.isEmpty {
        fetchArtwork(url: url, title: title, artist: artist, album: album, playing: playing)
      }
    }

    applyNowPlayingInfo(title: title, artist: artist, album: album, playing: playing)
  }

  private func applyNowPlayingInfo(title: String, artist: String, album: String, playing: Bool) {
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: title,
      MPMediaItemPropertyArtist: artist,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
    ]
    if !album.isEmpty {
      info[MPMediaItemPropertyAlbumTitle] = album
    }
    if let artwork = currentArtwork {
      info[MPMediaItemPropertyArtwork] = artwork
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  private func fetchArtwork(
    url: URL,
    title: String,
    artist: String,
    album: String,
    playing: Bool
  ) {
    URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
      guard let self = self,
            let data = data,
            let image = UIImage(data: data),
            url.absoluteString == self.currentImageUrl else { return }
      let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
      DispatchQueue.main.async {
        guard url.absoluteString == self.currentImageUrl else { return }
        self.currentArtwork = artwork
        self.applyNowPlayingInfo(title: title, artist: artist, album: album, playing: playing)
      }
    }.resume()
  }
}
