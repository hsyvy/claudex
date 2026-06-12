import ApplicationServices
import AppKit
import Darwin
import Foundation

NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.finishLaunching()

let arguments = Array(CommandLine.arguments.dropFirst())

func hasFlag(_ flag: String) -> Bool {
  arguments.contains(flag)
}

func value(after flag: String) -> String? {
  guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else {
    return nil
  }
  return arguments[index + 1]
}

let shouldPrompt = hasFlag("--prompt")
let shouldActivate = !hasFlag("--no-activate")
let delaySeconds = Double(value(after: "--delay") ?? "0.15") ?? 0.15
let clampedDelay = max(0.0, min(delaySeconds, 10.0))
let waitSeconds = Double(value(after: "--wait") ?? "5.0") ?? 5.0
let clampedWait = max(0.0, min(waitSeconds, 30.0))
let trustTimeoutSeconds = Double(value(after: "--trust-timeout") ?? "90.0") ?? 90.0
let clampedTrustTimeout = max(1.0, min(trustTimeoutSeconds, 300.0))
let postDelaySeconds = Double(value(after: "--post-delay") ?? "0.06") ?? 0.06
let clampedPostDelay = max(0.01, min(postDelaySeconds, 1.0))
let statusFile = value(after: "--status-file")
let bundleIdentifier = value(after: "--bundle-id") ?? "com.anthropic.claudefordesktop"
let applicationPath = value(after: "--app-path") ?? "/Applications/Claude.app"

func finish(_ code: Int32, _ message: String? = nil) -> Never {
  if let message {
    fputs("\(message)\n", stderr)
  }
  if let statusFile {
    let body = "\(code)\n\(message ?? "")\n"
    try? body.write(toFile: statusFile, atomically: true, encoding: .utf8)
  }
  exit(code)
}

func sleepSeconds(_ seconds: Double) {
  usleep(useconds_t(seconds * 1_000_000))
}

func axValue(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
  var value: CFTypeRef?
  let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
  guard result == .success else {
    return nil
  }
  return value
}

func axString(_ element: AXUIElement, _ attribute: String) -> String? {
  axValue(element, attribute) as? String
}

func axElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
  guard let value = axValue(element, attribute) else {
    return nil
  }
  return (value as! AXUIElement)
}

func axElements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
  axValue(element, attribute) as? [AXUIElement] ?? []
}

func runningClaude() -> NSRunningApplication? {
  NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first
}

func activateOrOpenClaude() -> NSRunningApplication? {
  if let app = runningClaude() {
    _ = app.activate(options: [.activateAllWindows])
    return app
  }

  let config = NSWorkspace.OpenConfiguration()
  config.activates = true
  let semaphore = DispatchSemaphore(value: 0)
  var openError: Error?
  var openedApp: NSRunningApplication?

  NSWorkspace.shared.openApplication(
    at: URL(fileURLWithPath: applicationPath),
    configuration: config
  ) { app, error in
    openedApp = app
    openError = error
    semaphore.signal()
  }

  _ = semaphore.wait(timeout: .now() + 5)
  if let openError {
    fputs("claudex-desktop-enter: could not activate Claude: \(openError)\n", stderr)
  }
  return openedApp ?? runningClaude()
}

func appSummary(_ app: NSRunningApplication?) -> [String] {
  guard let app else {
    return [
      "app.running=false",
      "app.bundleId=\(bundleIdentifier)"
    ]
  }

  let axApp = AXUIElementCreateApplication(app.processIdentifier)
  let windows = axElements(axApp, kAXWindowsAttribute)
  let focused = axElement(axApp, kAXFocusedUIElementAttribute)
  let focusedRole = focused.flatMap { axString($0, kAXRoleAttribute) } ?? "unknown"
  let focusedDescription = focused.flatMap { axString($0, kAXDescriptionAttribute) } ?? ""
  let focusedTitle = focused.flatMap { axString($0, kAXTitleAttribute) } ?? ""
  let windowTitle = windows.first.flatMap { axString($0, kAXTitleAttribute) } ?? ""

  return [
    "app.running=true",
    "app.bundleId=\(app.bundleIdentifier ?? bundleIdentifier)",
    "app.pid=\(app.processIdentifier)",
    "app.active=\(app.isActive)",
    "ax.windows=\(windows.count)",
    "ax.windowTitle=\(windowTitle)",
    "ax.focusedRole=\(focusedRole)",
    "ax.focusedDescription=\(focusedDescription)",
    "ax.focusedTitle=\(focusedTitle)"
  ]
}

func waitForClaudeReady(_ app: NSRunningApplication, timeout: Double) -> Bool {
  let deadline = Date().addingTimeInterval(timeout)

  repeat {
    if app.isTerminated {
      return false
    }
    let axApp = AXUIElementCreateApplication(app.processIdentifier)
    let windows = axElements(axApp, kAXWindowsAttribute)
    if app.isActive && !windows.isEmpty {
      return true
    }
    sleepSeconds(0.1)
  } while Date() < deadline

  return false
}

func accessibilityTrusted(prompt: Bool) -> Bool {
  let options = [
    kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt
  ] as CFDictionary
  return AXIsProcessTrustedWithOptions(options)
}

let trustOptions = [
  kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: shouldPrompt
] as CFDictionary

var axTrusted = AXIsProcessTrustedWithOptions(trustOptions)

if hasFlag("--wait-for-trust"), !axTrusted {
  let deadline = Date().addingTimeInterval(clampedTrustTimeout)
  repeat {
    sleepSeconds(0.5)
    axTrusted = accessibilityTrusted(prompt: false)
  } while !axTrusted && Date() < deadline
}

if hasFlag("--check") {
  finish(axTrusted ? 0 : 3)
}

if hasFlag("--diagnose") {
  var lines = ["trust.accessibility=\(axTrusted)"]
  if axTrusted {
    for line in appSummary(runningClaude()) {
      lines.append(line)
    }
  }
  for line in lines {
    print(line)
  }
  finish(axTrusted ? 0 : 3, lines.joined(separator: "\n"))
}

if !axTrusted {
  fputs(
    "claudex-desktop-enter: Accessibility trust check is false; attempting Return anyway and relying on caller log verification.\n",
    stderr
  )
}

if shouldActivate, let app = activateOrOpenClaude() {
  sleepSeconds(clampedDelay)
  if axTrusted && !waitForClaudeReady(app, timeout: clampedWait) {
    fputs("claudex-desktop-enter: Claude did not become active with a visible AX window before timeout\n", stderr)
  }
} else if shouldActivate {
  fputs("claudex-desktop-enter: Claude is not running and could not be opened\n", stderr)
}

let source = CGEventSource(stateID: .hidSystemState)
let returnKey: CGKeyCode = 36

guard
  let down = CGEvent(keyboardEventSource: source, virtualKey: returnKey, keyDown: true),
  let up = CGEvent(keyboardEventSource: source, virtualKey: returnKey, keyDown: false)
else {
  finish(1, "claudex-desktop-enter: could not create keyboard events")
}

down.post(tap: .cghidEventTap)
sleepSeconds(clampedPostDelay)
up.post(tap: .cghidEventTap)
finish(0)
