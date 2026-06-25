import ApplicationServices
import Foundation

if !CGPreflightPostEventAccess() {
  fputs("send-return: event posting is not trusted by macOS Accessibility/Input Monitoring\n", stderr)
  exit(3)
}

let source = CGEventSource(stateID: .hidSystemState)
let returnKey: CGKeyCode = 36

guard
  let down = CGEvent(keyboardEventSource: source, virtualKey: returnKey, keyDown: true),
  let up = CGEvent(keyboardEventSource: source, virtualKey: returnKey, keyDown: false)
else {
  fputs("send-return: could not create keyboard events\n", stderr)
  exit(1)
}

down.post(tap: .cghidEventTap)
usleep(60_000)
up.post(tap: .cghidEventTap)
