import AudioToolbox
import CoreHaptics
import SwiftUI
import UIKit

@MainActor
final class KeyboardSensoryPulse: ObservableObject {
  static let shared = KeyboardSensoryPulse()

  @Published private(set) var count = 0

  func trigger() { self.count &+= 1 }
}

@MainActor
private enum KeyboardCoreHaptic {
  private static var engine: CHHapticEngine?
  private static var player: (any CHHapticPatternPlayer)?
  private static var playerIntensity: Float?
  private static var unavailableError: String?
  private static var starting = false
  private static var generation: UInt64 = 0

  static func reset() {
    self.generation &+= 1
    self.engine?.stop(completionHandler: nil)
    self.engine = nil
    self.player = nil
    self.playerIntensity = nil
    self.unavailableError = nil
    self.starting = false
  }

  private static func makeEngine() throws -> CHHapticEngine {
    let newEngine = try CHHapticEngine()
    newEngine.playsHapticsOnly = true
    newEngine.isAutoShutdownEnabled = true
    self.generation &+= 1
    let generation = self.generation
    newEngine.resetHandler = {
      Task { @MainActor in
        self.invalidate(generation: generation)
      }
    }
    newEngine.stoppedHandler = { _ in
      Task { @MainActor in
        self.invalidate(generation: generation)
      }
    }
    return newEngine
  }

  private static func invalidate(generation: UInt64) {
    guard generation == self.generation else { return }
    self.reset()
    FeatureDiagnostics.record(.haptics, .interrupted)
  }

  private static func preparePlayer(strength: Double) throws -> any CHHapticPatternPlayer {
    let intensity = Float(max(0.15, min(1.0, strength)))
    if let player, playerIntensity == intensity { return player }
    guard let engine else { throw EngineError.missing }
    let event = CHHapticEvent(
      eventType: .hapticTransient,
      parameters: [
        CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.52)
      ],
      relativeTime: 0
    )
    let pattern = try CHHapticPattern(events: [event], parameters: [])
    let newPlayer = try engine.makePlayer(with: pattern)
    self.player = newPlayer
    self.playerIntensity = intensity
    return newPlayer
  }

  private enum EngineError: Error { case missing }

  private static func fail(_ error: any Error, prefix: String) -> String {
    let ns = error as NSError
    let detail = "\(prefix):\(ns.domain):\(ns.code)"
    self.reset()
    self.unavailableError = detail
    FeatureDiagnostics.record(.haptics, .failed)
    return detail
  }

  static func prewarm(strength: Double) {
    guard engine == nil, !starting, unavailableError == nil,
          CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
    self.starting = true
    let requestedGeneration = self.generation
    Task { @MainActor in
      self.beginPrewarm(strength: strength, requestedGeneration: requestedGeneration)
    }
  }

  private static func beginPrewarm(strength: Double, requestedGeneration: UInt64) {
    guard requestedGeneration == self.generation, self.starting else { return }
    do {
      let newEngine = try self.makeEngine()
      self.engine = newEngine
      let generation = self.generation
      newEngine.start { error in
        Task { @MainActor in
          guard generation == self.generation else { return }
          self.starting = false
          if let error {
            _ = self.fail(error, prefix: "engine-prewarm-failed")
          } else {
            do {
              _ = try self.preparePlayer(strength: strength)
              FeatureDiagnostics.record(.haptics, .ready)
            } catch {
              _ = self.fail(error, prefix: "engine-prewarm-failed")
            }
          }
        }
      }
    } catch {
      _ = self.fail(error, prefix: "engine-prewarm-failed")
    }
  }

  static func play(strength: Double, allowsSynchronousStart: Bool) -> String? {
    if let unavailableError { return unavailableError }
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
      return "hardware-unavailable"
    }
    if starting { return "engine-starting" }
    if engine == nil {
      guard allowsSynchronousStart else { return "engine-not-ready" }
      do {
        let newEngine = try self.makeEngine()
        self.engine = newEngine
        try newEngine.start()
      } catch {
        return self.fail(error, prefix: "engine-creation-failed")
      }
    }
    do {
      let player = try self.preparePlayer(strength: strength)
      try player.start(atTime: CHHapticTimeImmediate)
      return nil
    } catch {
      let ns = error as NSError
      self.reset()
      FeatureDiagnostics.record(.haptics, .interrupted)
      return "engine-play-failed:\(ns.domain):\(ns.code)"
    }
  }
}

@MainActor
enum KeyboardClickSound: String {
  case typing, modifier, delete

  // The resource set is finite (33 sounds); IDs live for the process lifetime.
  private static var loaded = [String: SystemSoundID]()
  private static var unavailable = Set<String>()

  func play() -> Bool {
    let settings = SharedSettings()
    let gain = self == .modifier ? settings.keyboardModifierGain
      : self == .delete ? settings.keyboardDeleteGain : 0
    let resource = KeyboardInteractionPolicy.soundResource(kind: self.rawValue, gain: gain)
    guard !Self.unavailable.contains(resource) else { return false }
    if let id = Self.loaded[resource] {
      AudioServicesPlaySystemSound(id)
      return true
    }

    var id: SystemSoundID = 0
    guard let url = Bundle.main.url(forResource: resource, withExtension: "wav"),
          AudioServicesCreateSystemSoundID(url as CFURL, &id) == 0 else {
      Self.unavailable.insert(resource)
      FeatureDiagnostics.record(.keyboardSound, .fallback)
      return false
    }
    // Keep audible feedback under the system sound-effects policy.
    var isUISound: UInt32 = 1
    guard AudioServicesSetProperty(
      kAudioServicesPropertyIsUISound,
      UInt32(MemoryLayout<SystemSoundID>.size), &id,
      UInt32(MemoryLayout<UInt32>.size), &isUISound
    ) == 0 else {
      AudioServicesDisposeSystemSoundID(id)
      Self.unavailable.insert(resource)
      FeatureDiagnostics.record(.keyboardSound, .fallback)
      return false
    }
    Self.loaded[resource] = id
    FeatureDiagnostics.record(.keyboardSound, .ready)
    AudioServicesPlaySystemSound(id)
    return true
  }
}

@MainActor
enum KeyboardHaptics {
  enum Technique: String, CaseIterable {
    case automatic, core, sensory, selection, soft, light, medium, heavy
    var displayName: String { self.rawValue.capitalized }
  }

  private static let selection = UISelectionFeedbackGenerator()
  private static let soft = UIImpactFeedbackGenerator(style: .soft)
  private static let light = UIImpactFeedbackGenerator(style: .light)
  private static let medium = UIImpactFeedbackGenerator(style: .medium)
  private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
  private static let isExtension = Bundle.main.bundleURL.pathExtension == "appex"
  private static var prepared = false
  private static var visible = false
  private static var firstRequestPending = true
  private static var activeOwner: ObjectIdentifier?
  private static var sensoryViewOwner: ObjectIdentifier?

  static func setSensoryViewReady(_ ready: Bool, owner: AnyObject) {
    let id = ObjectIdentifier(owner)
    if ready { sensoryViewOwner = id }
    else if sensoryViewOwner == id { sensoryViewOwner = nil }
  }

  private static var canUseSensoryFallback: Bool {
    isExtension && activeOwner != nil && activeOwner == sensoryViewOwner
  }

  // Native input clicks use the system keyboard's sound path. Other key
  // categories retain the recorded samples and the existing silent-mode policy.
  static func playKeySound(_ sound: KeyboardClickSound) {
    if (sound == .typing && isExtension) || !sound.play() {
      UIDevice.current.playInputClick()
    }
  }

  static func key(
    strength override: Double? = nil,
    enabled overrideEnabled: Bool? = nil,
    technique: Technique = .automatic,
    playsSound: Bool = true,
    sound: KeyboardClickSound = .typing
  ) {
    let settings = SharedSettings()
    if playsSound { self.playKeySound(sound) }
    let enabled = overrideEnabled ?? settings.keyboardHapticsEnabled
    let strength = min(1.0, max(0.15, override ?? settings.keyboardHapticStrength))
    let forceSample = firstRequestPending
    firstRequestPending = false
    guard enabled else {
      KeyboardHapticTrace.record(technique: technique.rawValue, enabled: false,
        fullAccess: settings.hasFullAccess, outcome: "disabled", forceSample: forceSample)
      return
    }

    let driver: KeyboardHapticDriver? = switch technique {
    case .automatic: settings.keyboardHapticDriver
    case .core: .coreHaptics
    case .sensory: .sensoryFeedback
    default: nil
    }
    if let driver {
      switch driver {
      case .coreHaptics:
        if let error = KeyboardCoreHaptic.play(strength: strength,
          allowsSynchronousStart: !isExtension) {
          if canUseSensoryFallback {
            KeyboardSensoryPulse.shared.trigger()
            KeyboardHapticTrace.record(technique: "core->sensory", enabled: true,
              fullAccess: settings.hasFullAccess, outcome: error, forceSample: forceSample)
          } else {
            triggerUIKit(technique: .automatic, strength: strength)
            KeyboardHapticTrace.record(technique: "core->uikit", enabled: true,
              fullAccess: settings.hasFullAccess, outcome: error, forceSample: forceSample)
          }
          if isExtension && visible {
            KeyboardCoreHaptic.prewarm(strength: strength)
          }
        } else {
          KeyboardHapticTrace.record(technique: "core", enabled: true,
            fullAccess: settings.hasFullAccess, outcome: "submitted", forceSample: forceSample)
        }
      case .sensoryFeedback:
        if !isExtension || canUseSensoryFallback {
          KeyboardSensoryPulse.shared.trigger()
          KeyboardHapticTrace.record(technique: "swiftui", enabled: true,
            fullAccess: settings.hasFullAccess, outcome: "triggered", forceSample: forceSample)
        } else {
          triggerUIKit(technique: .automatic, strength: strength)
          KeyboardHapticTrace.record(technique: "swiftui->uikit", enabled: true,
            fullAccess: settings.hasFullAccess, outcome: "view-unavailable", forceSample: forceSample)
        }
      case .uiKit:
        triggerUIKit(technique: .automatic, strength: strength)
        KeyboardHapticTrace.record(technique: "uikit", enabled: true,
          fullAccess: settings.hasFullAccess, outcome: "submitted", forceSample: forceSample)
      }
    } else {
      triggerUIKit(technique: technique, strength: strength)
      KeyboardHapticTrace.record(technique: technique.rawValue, enabled: true,
        fullAccess: settings.hasFullAccess, outcome: "submitted", forceSample: forceSample)
    }
  }

  private static func triggerUIKit(technique: Technique, strength: Double) {
    let resolved: Technique = if technique == .automatic {
      switch strength {
      case ..<0.30: .selection
      case ..<0.45: .soft
      case ..<0.70: .light
      case ..<0.85: .medium
      default: .heavy
      }
    } else {
      technique
    }
    if resolved == .selection {
      selection.selectionChanged()
      selection.prepare()
    } else {
      let generator: UIImpactFeedbackGenerator = switch resolved {
      case .soft: soft
      case .light: light
      case .medium: medium
      case .heavy: heavy
      case .automatic, .core, .sensory, .selection: light
      }
      generator.impactOccurred()
      generator.prepare()
    }
  }

  static func suspend(owner: AnyObject? = nil) {
    if let owner, let activeOwner, activeOwner != ObjectIdentifier(owner) { return }
    guard prepared else { return }
    prepared = false
    visible = false
    activeOwner = nil
    KeyboardCoreHaptic.reset()
    FeatureDiagnostics.record(.haptics, .stopped)
  }

  static func prepare(owner: AnyObject? = nil, visible: Bool = false) {
    let settings = SharedSettings()
    guard settings.keyboardHapticsEnabled else {
      if prepared { suspend() } else { KeyboardCoreHaptic.reset() }
      return
    }
    if let owner {
      let id = ObjectIdentifier(owner)
      if activeOwner != id {
        if prepared { suspend() }
        activeOwner = id
      }
    }
    if !prepared {
      prepared = true
      firstRequestPending = true
      FeatureDiagnostics.record(.haptics, .started)
      selection.prepare()
      soft.prepare()
      light.prepare()
      medium.prepare()
      heavy.prepare()
    }
    if visible { self.visible = true }
    if self.visible && settings.keyboardHapticDriver == .coreHaptics {
      KeyboardCoreHaptic.prewarm(strength: settings.keyboardHapticStrength)
    }
  }
}
