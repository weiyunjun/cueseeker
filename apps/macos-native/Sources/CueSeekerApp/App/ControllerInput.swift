import CueSeekerCore
import Foundation

enum ControllerButton: Hashable, Sendable {
    case south
    case east
    case west
    case north
    case auxiliaryLeft
    case auxiliaryRight
    case centerSurface
    case leftShoulder
    case rightShoulder
    case leftTrigger
    case rightTrigger
    case leftThumbstick
    case rightThumbstick
}

enum ControllerDirection: Hashable, Sendable {
    case up
    case down
    case left
    case right
}

enum ControllerDirectionalSource: Hashable, Sendable {
    case directionalPad
    case leftThumbstick
}

enum ControllerInput: Hashable, Sendable {
    case button(ControllerButton, isRepeat: Bool = false)
    case direction(
        ControllerDirection,
        source: ControllerDirectionalSource,
        isRepeat: Bool
    )

    var playbackHoldFreezeInput: ControllerInput? {
        switch self {
        case .direction(.left, let source, _): .direction(.left, source: source, isRepeat: false)
        case .direction(.right, let source, _): .direction(.right, source: source, isRepeat: false)
        case .button(.leftTrigger, _): .button(.leftTrigger, isRepeat: false)
        case .button(.rightTrigger, _): .button(.rightTrigger, isRepeat: false)
        default: nil
        }
    }

    var playbackHoldControllerInput: PlaybackHoldControllerInput? {
        switch self {
        case .direction(.left, .directionalPad, _): .directionalPadLeft
        case .direction(.right, .directionalPad, _): .directionalPadRight
        case .direction(.left, .leftThumbstick, _): .leftThumbstickLeft
        case .direction(.right, .leftThumbstick, _): .leftThumbstickRight
        case .button(.leftTrigger, _): .leftTrigger
        case .button(.rightTrigger, _): .rightTrigger
        default: nil
        }
    }
}

struct ControllerThumbstickInterpreter {
    let activationThreshold: Float
    let releaseThreshold: Float
    private(set) var activeDirection: ControllerDirection?

    init(
        activationThreshold: Float = 0.65,
        releaseThreshold: Float = 0.35
    ) {
        precondition(releaseThreshold < activationThreshold)
        self.activationThreshold = activationThreshold
        self.releaseThreshold = releaseThreshold
    }

    mutating func update(x: Float, y: Float) -> ControllerDirection? {
        let horizontalMagnitude = abs(x)
        let verticalMagnitude = abs(y)

        if activeDirection != nil {
            if max(horizontalMagnitude, verticalMagnitude) <= releaseThreshold {
                activeDirection = nil
            }
            return nil
        }

        guard max(horizontalMagnitude, verticalMagnitude) >= activationThreshold else {
            return nil
        }

        let direction: ControllerDirection
        if horizontalMagnitude > verticalMagnitude {
            direction = x < 0 ? .left : .right
        } else {
            direction = y < 0 ? .down : .up
        }
        activeDirection = direction
        return direction
    }

    mutating func reset() {
        activeDirection = nil
    }
}
