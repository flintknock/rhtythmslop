import Foundation
import GameController
import Combine
#if os(macOS)
import AppKit
#endif

/// Native iOS/iPadOS/macOS GameController & Keyboard manager supporting DualSense, Xbox,
/// Switch Pro, MFi gamepads, and hardware keyboards with zero-bounce analog trigger hysteresis.
@MainActor
final class GameControllerManager: ObservableObject {
    @Published private(set) var isControllerConnected: Bool = false
    @Published private(set) var controllerName: String = "No Controller"
    @Published private(set) var pressedLanes: [Bool] = Array(repeating: false, count: LanePalette.laneCount)
    @Published private(set) var isStrumActive: Bool = false
    @Published private(set) var lastInputLabel: String = ""

    var preset: ControllerPreset = .classicTriggers {
        didSet {
            if preset != oldValue {
                rebindActiveController()
            }
        }
    }

    var leftyFlip: Bool = false

    // Gameplay / Editor event callbacks
    var onLaneDown: ((Int) -> Void)?
    var onLaneUp: ((Int) -> Void)?
    var onStrum: (() -> Void)?
    var onOverdrive: (() -> Void)?
    var onPause: (() -> Void)?

    // Edge-detection states per raw button to eliminate analog trigger jitter
    private var controllerLaneStates = Array(repeating: false, count: LanePalette.laneCount)
    private var keyboardLaneStates = Array(repeating: false, count: LanePalette.laneCount)
    private var touchLaneStates = Array(repeating: false, count: LanePalette.laneCount)

    private var rightStickStrumState: Int = 0 // -1 down, 0 neutral, +1 up
    private var dpadUpPressed = false
    private var dpadDownPressed = false
    private var leftTriggerOverdrivePressed = false
    private var rightTriggerOverdrivePressed = false

    private var observers: [NSObjectProtocol] = []
    #if os(macOS)
    private var macKeyMonitor: Any?
    private var macPressedKeysByRawLane: [Set<UInt16>] = Array(repeating: [], count: LanePalette.laneCount)
    #endif

    init() {
        setupNotifications()
        refreshConnectedControllers()
        #if os(macOS)
        installMacKeyboardMonitor()
        #else
        bindKeyboardIfPresent()
        #endif
    }

    deinit {
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
        }
        #if os(macOS)
        if let monitor = macKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        #endif
    }

    private func setupNotifications() {
        let connectObs = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshConnectedControllers()
            }
        }

        let disconnectObs = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshConnectedControllers()
            }
        }

        #if os(macOS)
        let resignObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.clearKeyboardLanes()
            }
        }
        observers = [connectObs, disconnectObs, resignObs]
        #else
        let kbConnectObs = NotificationCenter.default.addObserver(
            forName: .GCKeyboardDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.bindKeyboardIfPresent()
            }
        }

        observers = [connectObs, disconnectObs, kbConnectObs]
        #endif
    }

    func refreshConnectedControllers() {
        let controllers = GCController.controllers()
        if let active = controllers.first(where: { $0.extendedGamepad != nil }) ?? controllers.first {
            isControllerConnected = true
            controllerName = active.vendorName ?? "Game Controller"
            bind(controller: active)
        } else {
            isControllerConnected = false
            controllerName = "No Controller"
            resetControllerStates()
        }
    }

    private func rebindActiveController() {
        resetControllerStates()
        if let active = GCController.controllers().first(where: { $0.extendedGamepad != nil }) {
            bind(controller: active)
        }
    }

    private func resetControllerStates() {
        for lane in 0..<LanePalette.laneCount {
            if controllerLaneStates[lane] {
                controllerLaneStates[lane] = false
                updateCombinedLaneState(lane)
            }
        }
        isStrumActive = false
        rightStickStrumState = 0
        dpadUpPressed = false
        dpadDownPressed = false
        leftTriggerOverdrivePressed = false
        rightTriggerOverdrivePressed = false
    }

    func displayLabel(for lane: Int, preset: ControllerPreset) -> String {
        #if os(macOS)
        if !isControllerConnected {
            return preset.keyboardLabel(for: lane)
        }
        #endif
        return preset.label(for: lane)
    }

    private func mapLogicalLane(_ rawLane: Int) -> Int {
        guard rawLane >= 0 && rawLane < LanePalette.laneCount else { return rawLane }
        return leftyFlip ? (LanePalette.laneCount - 1 - rawLane) : rawLane
    }

    // MARK: - Touch Bridge (called by MultiTouchLanePadView)

    func setTouchLane(_ lane: Int, pressed: Bool) {
        guard lane >= 0 && lane < LanePalette.laneCount else { return }
        guard touchLaneStates[lane] != pressed else { return }
        touchLaneStates[lane] = pressed
        updateCombinedLaneState(lane)
    }

    func clearTouchLanes() {
        for lane in 0..<LanePalette.laneCount {
            if touchLaneStates[lane] {
                touchLaneStates[lane] = false
                updateCombinedLaneState(lane)
            }
        }
    }

    // MARK: - Combined Input Dispatch

    private func setControllerLane(_ rawLane: Int, pressed: Bool, label: String) {
        let lane = mapLogicalLane(rawLane)
        guard lane >= 0 && lane < LanePalette.laneCount else { return }
        guard controllerLaneStates[lane] != pressed else { return }
        controllerLaneStates[lane] = pressed
        if pressed {
            lastInputLabel = "\(label) → Lane \(lane + 1)"
        }
        updateCombinedLaneState(lane)
    }

    private func setKeyboardLane(_ rawLane: Int, pressed: Bool, label: String) {
        let lane = mapLogicalLane(rawLane)
        guard lane >= 0 && lane < LanePalette.laneCount else { return }
        guard keyboardLaneStates[lane] != pressed else { return }
        keyboardLaneStates[lane] = pressed
        if pressed {
            lastInputLabel = "Key \(label) → Lane \(lane + 1)"
        }
        updateCombinedLaneState(lane)
    }

    private func updateCombinedLaneState(_ lane: Int) {
        let combined = controllerLaneStates[lane] || keyboardLaneStates[lane] || touchLaneStates[lane]
        if pressedLanes[lane] != combined {
            pressedLanes[lane] = combined
            if combined {
                onLaneDown?(lane)
            } else {
                onLaneUp?(lane)
            }
        }
    }

    private func fireStrum(label: String) {
        lastInputLabel = "Strum (\(label))"
        isStrumActive = true
        onStrum?()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90_000_000)
            self.isStrumActive = false
        }
    }

    // MARK: - Gamepad Binding

    private func bind(controller: GCController) {
        guard let gamepad = controller.extendedGamepad else { return }

        // Clear all existing handlers before applying current preset
        let allButtons: [GCControllerButtonInput?] = [
            gamepad.leftTrigger, gamepad.leftShoulder,
            gamepad.rightShoulder, gamepad.rightTrigger,
            gamepad.buttonA, gamepad.buttonB, gamepad.buttonX, gamepad.buttonY,
            gamepad.dpad.left, gamepad.dpad.right, gamepad.dpad.up, gamepad.dpad.down,
            gamepad.buttonMenu, gamepad.buttonOptions,
            gamepad.leftThumbstickButton, gamepad.rightThumbstickButton
        ]
        for btn in allButtons {
            btn?.pressedChangedHandler = nil
            btn?.valueChangedHandler = nil
        }
        gamepad.rightThumbstick.valueChangedHandler = nil

        // Helper for analog triggers with hysteresis so pressing L2/R2 never double-fires
        func bindAnalogTrigger(_ trigger: GCControllerButtonInput, rawLane: Int, label: String) {
            trigger.valueChangedHandler = { [weak self] _, value, _ in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    let lane = self.mapLogicalLane(rawLane)
                    let currentlyPressed = self.controllerLaneStates[lane]
                    if !currentlyPressed && value >= 0.30 {
                        self.setControllerLane(rawLane, pressed: true, label: label)
                    } else if currentlyPressed && value <= 0.14 {
                        self.setControllerLane(rawLane, pressed: false, label: label)
                    }
                }
            }
        }

        // Helper for digital buttons
        func bindDigitalLane(_ button: GCControllerButtonInput, rawLane: Int, label: String) {
            button.pressedChangedHandler = { [weak self] _, _, pressed in
                Task { @MainActor [weak self] in
                    self?.setControllerLane(rawLane, pressed: pressed, label: label)
                }
            }
        }

        switch preset {
        case .classicTriggers:
            bindAnalogTrigger(gamepad.leftTrigger, rawLane: 0, label: "L2")
            bindDigitalLane(gamepad.leftShoulder, rawLane: 1, label: "L1")
            bindDigitalLane(gamepad.rightShoulder, rawLane: 2, label: "R1")
            bindAnalogTrigger(gamepad.rightTrigger, rawLane: 3, label: "R2")
            bindDigitalLane(gamepad.buttonA, rawLane: 4, label: "A/✕")

            // Bonus: Y/Triangle activates Overdrive in classic triggers layout
            gamepad.buttonY.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor [weak self] in
                    self?.lastInputLabel = "Overdrive (Y/△)"
                    self?.onOverdrive?()
                }
            }

        case .festivalSplit:
            bindDigitalLane(gamepad.dpad.left, rawLane: 0, label: "◀")
            bindDigitalLane(gamepad.dpad.right, rawLane: 1, label: "▶")
            bindDigitalLane(gamepad.buttonX, rawLane: 2, label: "X/□")
            bindDigitalLane(gamepad.buttonY, rawLane: 3, label: "Y/△")
            bindDigitalLane(gamepad.buttonB, rawLane: 4, label: "B/○")

            // Triggers activate Overdrive in Festival Split layout (with hysteresis)
            gamepad.leftTrigger.valueChangedHandler = { [weak self] _, value, _ in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    if !self.leftTriggerOverdrivePressed && value >= 0.65 {
                        self.leftTriggerOverdrivePressed = true
                        self.lastInputLabel = "Overdrive (L2)"
                        self.onOverdrive?()
                    } else if self.leftTriggerOverdrivePressed && value <= 0.25 {
                        self.leftTriggerOverdrivePressed = false
                    }
                }
            }
            gamepad.rightTrigger.valueChangedHandler = { [weak self] _, value, _ in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    if !self.rightTriggerOverdrivePressed && value >= 0.65 {
                        self.rightTriggerOverdrivePressed = true
                        self.lastInputLabel = "Overdrive (R2)"
                        self.onOverdrive?()
                    } else if self.rightTriggerOverdrivePressed && value <= 0.25 {
                        self.rightTriggerOverdrivePressed = false
                    }
                }
            }

        case .bumpersAndFace:
            bindDigitalLane(gamepad.leftShoulder, rawLane: 0, label: "L1")
            bindDigitalLane(gamepad.buttonX, rawLane: 1, label: "X/□")
            bindDigitalLane(gamepad.buttonY, rawLane: 2, label: "Y/△")
            bindDigitalLane(gamepad.buttonB, rawLane: 3, label: "B/○")
            bindDigitalLane(gamepad.rightShoulder, rawLane: 4, label: "R1")

            gamepad.leftTrigger.valueChangedHandler = { [weak self] _, value, _ in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    if !self.leftTriggerOverdrivePressed && value >= 0.65 {
                        self.leftTriggerOverdrivePressed = true
                        self.lastInputLabel = "Overdrive (L2)"
                        self.onOverdrive?()
                    } else if self.leftTriggerOverdrivePressed && value <= 0.25 {
                        self.leftTriggerOverdrivePressed = false
                    }
                }
            }
        }

        // Universal Strum Inputs: D-pad Up/Down + Right Thumbstick Up/Down
        gamepad.dpad.up.pressedChangedHandler = { [weak self] _, _, pressed in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if pressed && !self.dpadUpPressed {
                    self.dpadUpPressed = true
                    self.fireStrum(label: "▲")
                } else if !pressed {
                    self.dpadUpPressed = false
                }
            }
        }

        gamepad.dpad.down.pressedChangedHandler = { [weak self] _, _, pressed in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if pressed && !self.dpadDownPressed {
                    self.dpadDownPressed = true
                    self.fireStrum(label: "▼")
                } else if !pressed {
                    self.dpadDownPressed = false
                }
            }
        }

        gamepad.rightThumbstick.valueChangedHandler = { [weak self] _, _, yValue in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if yValue >= 0.58 && self.rightStickStrumState != 1 {
                    self.rightStickStrumState = 1
                    self.fireStrum(label: "R-Stick ↑")
                } else if yValue <= -0.58 && self.rightStickStrumState != -1 {
                    self.rightStickStrumState = -1
                    self.fireStrum(label: "R-Stick ↓")
                } else if abs(yValue) <= 0.24 {
                    self.rightStickStrumState = 0
                }
            }
        }

        // Universal Overdrive Buttons: Options/Share/View or L3/R3
        gamepad.buttonOptions?.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                self?.lastInputLabel = "Overdrive (View/Share)"
                self?.onOverdrive?()
            }
        }
        gamepad.leftThumbstickButton?.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                self?.lastInputLabel = "Overdrive (L3)"
                self?.onOverdrive?()
            }
        }
        gamepad.rightThumbstickButton?.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                self?.lastInputLabel = "Overdrive (R3)"
                self?.onOverdrive?()
            }
        }

        // Universal Pause Button: Menu/Options
        gamepad.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                self?.lastInputLabel = "Pause (Menu)"
                self?.onPause?()
            }
        }
    }

    func clearKeyboardLanes() {
        #if os(macOS)
        macPressedKeysByRawLane = Array(repeating: [], count: LanePalette.laneCount)
        #endif
        for lane in 0..<LanePalette.laneCount {
            if keyboardLaneStates[lane] {
                keyboardLaneStates[lane] = false
                updateCombinedLaneState(lane)
            }
        }
    }

    // MARK: - Keyboard Support (AppKit on macOS / GCKeyboard on iPadOS)

    #if os(macOS)
    private func installMacKeyboardMonitor() {
        macKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self = self else { return event }
            // Never intercept Cmd/Ctrl shortcuts (Cmd+Q, Cmd+W, Cmd+H, etc.)
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            if !mods.isEmpty {
                return event
            }
            // Allow normal typing if a text view ever has focus
            if NSApp.keyWindow?.firstResponder is NSTextView {
                return event
            }
            let consumed = self.handleMacKeyEvent(event)
            return consumed ? nil : event
        }
    }

    private func handleMacKeyEvent(_ event: NSEvent) -> Bool {
        let isDown = (event.type == .keyDown)
        let keyCode = event.keyCode

        // Map ANSI hardware keyCodes -> (rawLane, label)
        // Supports A-S-J-K-L, A-S-D-F-G, and 1-2-3-4-5 simultaneously
        let laneMapping: (Int, String)?
        switch keyCode {
        case 0:  laneMapping = (0, "A")
        case 18: laneMapping = (0, "1")
        case 1:  laneMapping = (1, "S")
        case 19: laneMapping = (1, "2")
        case 38: laneMapping = (2, "J")
        case 2:  laneMapping = (2, "D")
        case 20: laneMapping = (2, "3")
        case 40: laneMapping = (3, "K")
        case 3:  laneMapping = (3, "F")
        case 21: laneMapping = (3, "4")
        case 37: laneMapping = (4, "L")
        case 5:  laneMapping = (4, "G")
        case 23: laneMapping = (4, "5")
        default: laneMapping = nil
        }

        if let (rawLane, label) = laneMapping {
            if isDown {
                if event.isARepeat { return true }
                macPressedKeysByRawLane[rawLane].insert(keyCode)
                setKeyboardLane(rawLane, pressed: true, label: label)
            } else {
                macPressedKeysByRawLane[rawLane].remove(keyCode)
                if macPressedKeysByRawLane[rawLane].isEmpty {
                    setKeyboardLane(rawLane, pressed: false, label: label)
                }
            }
            return true
        }

        // Only capture action keys (Strum, Overdrive, Pause) when gameplay or editor hooks are active
        let hasActionHandlers = (onStrum != nil || onOverdrive != nil || onPause != nil)
        guard hasActionHandlers else { return false }

        switch keyCode {
        case 126, 125, 36, 76: // UpArrow, DownArrow, Return, KeypadEnter
            if isDown && !event.isARepeat {
                fireStrum(label: keyCode == 126 ? "↑" : (keyCode == 125 ? "↓" : "Enter"))
            }
            return true
        case 49: // Spacebar
            if isDown && !event.isARepeat {
                lastInputLabel = "Overdrive (Space)"
                onOverdrive?()
            }
            return true
        case 53: // Escape
            if isDown && !event.isARepeat {
                lastInputLabel = "Pause (Esc)"
                onPause?()
            }
            return true
        default:
            return false
        }
    }
    #else
    private func bindKeyboardIfPresent() {
        guard let keyboard = GCKeyboard.coalesced?.keyboardInput else { return }
        keyboard.keyChangedHandler = { [weak self] _, _, keyCode, pressed in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                switch keyCode {
                case .keyA, .one:
                    self.setKeyboardLane(0, pressed: pressed, label: "A")
                case .keyS, .two:
                    self.setKeyboardLane(1, pressed: pressed, label: "S")
                case .keyJ, .keyD, .three:
                    self.setKeyboardLane(2, pressed: pressed, label: "J")
                case .keyK, .keyF, .four:
                    self.setKeyboardLane(3, pressed: pressed, label: "K")
                case .keyL, .keyG, .five:
                    self.setKeyboardLane(4, pressed: pressed, label: "L")
                case .upArrow, .downArrow, .returnOrEnter:
                    if pressed {
                        self.fireStrum(label: "Key")
                    }
                case .spacebar:
                    if pressed {
                        self.lastInputLabel = "Overdrive (Space)"
                        self.onOverdrive?()
                    }
                case .escape:
                    if pressed {
                        self.lastInputLabel = "Pause (Esc)"
                        self.onPause?()
                    }
                default:
                    break
                }
            }
        }
    }
    #endif
}
