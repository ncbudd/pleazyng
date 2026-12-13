import AVFoundation
import AVKit
import Cocoa
import QuartzCore

/// Delegate to notify the plugin of PiP lifecycle and playback events.
protocol MpvPipDelegate: AnyObject {
  func pipWillStart()
  func pipDidStart()
  func pipDidStop(restored: Bool)
  func pipDidFailToStart(error: Error?)
  func pipSetPlaying(_ playing: Bool)
  func pipSkip(byInterval seconds: Double, completion: @escaping () -> Void)
  var isPipPlaying: Bool { get }
  var pipDuration: Double { get }
  var pipPosition: Double { get }
}

/// Encapsulates macOS Picture-in-Picture using Apple's public AVKit API.
///
/// AVKit hosts the existing sample-buffer display layer directly and scales it
/// to the PiP window. The renderer keeps ownership of the layer throughout the
/// session; PiP subtitles are composited into its samples while PiP is active.
final class MpvPipController: NSObject, AVPictureInPictureControllerDelegate,
  AVPictureInPictureSampleBufferPlaybackDelegate
{
  private var pictureInPictureController: AVPictureInPictureController?
  private weak var sampleBufferDisplayLayer: AVSampleBufferDisplayLayer?
  private weak var sourceWindow: NSWindow?
  weak var delegate: MpvPipDelegate?
  private var startRequested = false
  private var restoreRequested = false
  private(set) var autoPipEnabled = false

  var isActive: Bool {
    startRequested || pictureInPictureController?.isPictureInPictureActive == true
  }

  init(sampleBufferDisplayLayer: AVSampleBufferDisplayLayer) {
    self.sampleBufferDisplayLayer = sampleBufferDisplayLayer
    super.init()
    if #available(macOS 12.3, *) {
      let source = AVPictureInPictureController.ContentSource(
        sampleBufferDisplayLayer: sampleBufferDisplayLayer,
        playbackDelegate: self
      )
      pictureInPictureController = AVPictureInPictureController(contentSource: source)
      pictureInPictureController?.delegate = self
    }
  }

  static var isSupported: Bool {
    guard #available(macOS 12.3, *) else { return false }
    return AVPictureInPictureController.isPictureInPictureSupported()
  }

  func startPip(window: NSWindow) -> Bool {
    guard !isActive, pictureInPictureController != nil else { return false }
    sourceWindow = window
    restoreRequested = false
    startRequested = true
    attemptStart(remaining: 40)
    return true
  }

  private func attemptStart(remaining: Int) {
    DispatchQueue.main.async { [weak self] in
      guard let self, self.startRequested, let controller = self.pictureInPictureController else {
        return
      }
      guard controller.isPictureInPicturePossible else {
        guard remaining > 0 else {
          self.startRequested = false
          self.delegate?.pipDidFailToStart(error: nil)
          return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
          self?.attemptStart(remaining: remaining - 1)
        }
        return
      }
      controller.startPictureInPicture()
    }
  }

  func stopPip() {
    restoreRequested = false
    if startRequested, pictureInPictureController?.isPictureInPictureActive != true {
      startRequested = false
      delegate?.pipDidFailToStart(error: nil)
      return
    }
    pictureInPictureController?.stopPictureInPicture()
  }

  func setPlaying(_: Bool) {
    pictureInPictureController?.invalidatePlaybackState()
  }

  func setAutoStart(_ enabled: Bool) {
    autoPipEnabled = enabled
  }

  func invalidatePlaybackState() {
    pictureInPictureController?.invalidatePlaybackState()
  }

  // MARK: - AVPictureInPictureControllerDelegate

  func pictureInPictureControllerWillStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    delegate?.pipWillStart()
  }

  func pictureInPictureControllerDidStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    startRequested = false
    delegate?.pipDidStart()
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    startRequested = false
    delegate?.pipDidFailToStart(error: error)
  }

  func pictureInPictureControllerWillStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {}

  func pictureInPictureControllerDidStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    startRequested = false
    delegate?.pipDidStop(restored: restoreRequested)
    restoreRequested = false
    sourceWindow = nil
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
      @escaping (Bool) -> Void
  ) {
    guard let window = sourceWindow else {
      completionHandler(false)
      return
    }
    restoreRequested = true
    NSApp.activate(ignoringOtherApps: true)
    window.deminiaturize(nil)
    completionHandler(true)
  }

  // MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    setPlaying playing: Bool
  ) {
    delegate?.pipSetPlaying(playing)
  }

  func pictureInPictureControllerTimeRangeForPlayback(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> CMTimeRange {
    guard let timebase = sampleBufferDisplayLayer?.controlTimebase,
      let delegate, delegate.pipDuration.isFinite, delegate.pipDuration > 0
    else {
      return CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    let duration = delegate.pipDuration
    let position = min(max(delegate.pipPosition, 0), duration)
    let positionTime = CMTime(seconds: position, preferredTimescale: 1_000_000_000)
    let durationTime = CMTime(seconds: duration, preferredTimescale: 1_000_000_000)
    let start = CMTimeSubtract(CMTimebaseGetTime(timebase), positionTime)
    return CMTimeRange(start: start, duration: durationTime)
  }

  func pictureInPictureControllerIsPlaybackPaused(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> Bool {
    !(delegate?.isPipPlaying ?? false)
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    didTransitionToRenderSize newRenderSize: CMVideoDimensions
  ) {}

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    skipByInterval skipInterval: CMTime,
    completion completionHandler: @escaping () -> Void
  ) {
    let seconds = CMTimeGetSeconds(skipInterval)
    guard seconds.isFinite, let delegate else {
      completionHandler()
      return
    }
    delegate.pipSkip(byInterval: seconds, completion: completionHandler)
  }
}

/// AppKit view that hosts renderer layers in a separate, user-detachable window.
final class MpvVideoLayerHostView: NSView {
  init(layers: [CALayer], size: NSSize) {
    super.init(frame: NSRect(origin: .zero, size: size))
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layers.forEach { layer?.addSublayer($0) }
    CATransaction.commit()
    sizeLayers()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func viewDidMoveToSuperview() {
    super.viewDidMoveToSuperview()
    guard let superview else { return }
    autoresizingMask = [.width, .height]
    frame = superview.bounds
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    sizeLayers()
  }

  override func layout() {
    super.layout()
    sizeLayers()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    sizeLayers()
  }

  func releaseLayers() -> [CALayer] {
    let layers = layer?.sublayers ?? []
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layers.forEach { $0.removeFromSuperlayer() }
    CATransaction.commit()
    return layers
  }

  private func sizeLayers() {
    guard let layers = layer?.sublayers, bounds.width > 0, bounds.height > 0 else { return }
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for sublayer in layers where sublayer is AVSampleBufferDisplayLayer {
      sublayer.bounds = CGRect(origin: .zero, size: bounds.size)
      sublayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
      sublayer.contentsScale = scale
    }
    CATransaction.commit()
  }
}
