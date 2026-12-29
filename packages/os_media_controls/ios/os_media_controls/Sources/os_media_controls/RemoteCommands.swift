import MediaPlayer
import UIKit

extension OsMediaControlsPlugin {
    private var commandCenter: MPRemoteCommandCenter { .shared() }

    func setupRemoteCommandCenter() {
        // Play command
        commandCenter.playCommand.isEnabled = true
        commandCenter.playCommand.addTarget { [weak self] _ in
            self?.sendPlaybackCommand(defaultType: "play")
            return .success
        }

        // Pause command
        commandCenter.pauseCommand.isEnabled = true
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            self?.sendPlaybackCommand(defaultType: "pause")
            return .success
        }

        // Toggle play/pause command
        commandCenter.togglePlayPauseCommand.isEnabled = true
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.sendPlaybackCommand(defaultType: "togglePlayPause")
            return .success
        }

        // Next track command
        commandCenter.nextTrackCommand.isEnabled = true
        commandCenter.nextTrackCommand.addTarget { [weak self] _ in
            self?.sendEvent(["type": "next"])
            return .success
        }

        // Previous track command
        commandCenter.previousTrackCommand.isEnabled = true
        commandCenter.previousTrackCommand.addTarget { [weak self] _ in
            self?.sendEvent(["type": "previous"])
            return .success
        }

        setupSeekCommands()
        setupRateCommand()
    }

    private func setupSeekCommands() {
        // Change playback position command (seek)
        commandCenter.changePlaybackPositionCommand.isEnabled = true
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let positionEvent = event as? MPChangePlaybackPositionCommandEvent {
                self?.sendEvent([
                    "type": "seek",
                    "position": positionEvent.positionTime
                ])
            }
            return .success
        }

        // Skip forward command
        commandCenter.skipForwardCommand.isEnabled = false // Disabled by default
        commandCenter.skipForwardCommand.addTarget { [weak self] event in
            if let skipEvent = event as? MPSkipIntervalCommandEvent {
                self?.sendEvent([
                    "type": "skipForward",
                    "interval": skipEvent.interval
                ])
            } else {
                self?.sendEvent(["type": "skipForward"])
            }
            return .success
        }

        // Skip backward command
        commandCenter.skipBackwardCommand.isEnabled = false // Disabled by default
        commandCenter.skipBackwardCommand.addTarget { [weak self] event in
            if let skipEvent = event as? MPSkipIntervalCommandEvent {
                self?.sendEvent([
                    "type": "skipBackward",
                    "interval": skipEvent.interval
                ])
            } else {
                self?.sendEvent(["type": "skipBackward"])
            }
            return .success
        }
    }

    private func setupRateCommand() {
        // Change playback rate command
        commandCenter.changePlaybackRateCommand.isEnabled = true
        commandCenter.changePlaybackRateCommand.supportedPlaybackRates = [0.5, 1.0, 1.5, 2.0]
        commandCenter.changePlaybackRateCommand.addTarget { [weak self] event in
            if let rateEvent = event as? MPChangePlaybackRateCommandEvent {
                self?.sendEvent([
                    "type": "setSpeed",
                    "speed": rateEvent.playbackRate
                ])
            }
            return .success
        }
    }

    private var commands: [String: MPRemoteCommand] {
        [
            "play": commandCenter.playCommand,
            "pause": commandCenter.pauseCommand,
            "next": commandCenter.nextTrackCommand,
            "previous": commandCenter.previousTrackCommand,
            "seek": commandCenter.changePlaybackPositionCommand,
            "skipForward": commandCenter.skipForwardCommand,
            "skipBackward": commandCenter.skipBackwardCommand,
            "changeSpeed": commandCenter.changePlaybackRateCommand
        ]
    }

    func enableControls(arguments: [String]?) {
        ensureHandlersRegistered()
        setControls(arguments, enabled: true)
    }

    func disableControls(arguments: [String]?) {
        setControls(arguments, enabled: false)
    }

    private func setControls(_ names: [String]?, enabled: Bool) {
        let available = commands
        for name in names ?? [] {
            available[name]?.isEnabled = enabled
        }
    }

    func clearRemoteCommands() {
        var targets = Array(commands.values)
        targets.append(commandCenter.togglePlayPauseCommand)
        for command in targets {
            command.removeTarget(nil)
            command.isEnabled = false
        }
        handlersCleared = true
    }

    func setSkipIntervals(arguments: [String: Any]?) {
        ensureHandlersRegistered()

        guard let args = arguments else { return }

        if let forward = args["forward"] as? Int {
            commandCenter.skipForwardCommand.isEnabled = true
            commandCenter.skipForwardCommand.preferredIntervals = [NSNumber(value: forward)]
        }

        if let backward = args["backward"] as? Int {
            commandCenter.skipBackwardCommand.isEnabled = true
            commandCenter.skipBackwardCommand.preferredIntervals = [NSNumber(value: backward)]
        }
    }

    func ensureHandlersRegistered() {
        guard handlersCleared else { return }
        setupRemoteCommandCenter()
        handlersCleared = false
    }

    private func sendPlaybackCommand(defaultType: String) {
        let eventType = playbackCommandEventType(defaultType)
        #if os(tvOS)
        if eventType == "togglePlayPause" && shouldSuppressDuplicateTvPlayPauseEvent() {
            return
        }
        #endif
        sendEvent(["type": eventType])
    }

    private func playbackCommandEventType(_ defaultType: String) -> String {
        #if os(tvOS)
        // The Siri Remote has one Play/Pause button, but tvOS may surface it
        // through playCommand or pauseCommand depending on system state. Emit a
        // toggle so the app can decide from its authoritative player state.
        return "togglePlayPause"
        #else
        return defaultType
        #endif
    }

    #if os(tvOS)
    func setupTvPlayPauseGestureRecognizer(on view: UIView?) {
        guard tvPlayPauseGestureRecognizer == nil, let view = view else { return }

        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTvPlayPauseGesture(_:)))
        recognizer.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
        recognizer.delegate = self
        view.addGestureRecognizer(recognizer)
        tvPlayPauseGestureRecognizer = recognizer
    }

    @objc private func handleTvPlayPauseGesture(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .recognized else { return }
        sendPlaybackCommand(defaultType: "togglePlayPause")
    }

    private func shouldSuppressDuplicateTvPlayPauseEvent() -> Bool {
        let tvPlayPauseDuplicateWindow: TimeInterval = 0.2
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastTvPlayPauseEventTime < tvPlayPauseDuplicateWindow {
            return true
        }
        lastTvPlayPauseEventTime = now
        return false
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
    #endif
}
