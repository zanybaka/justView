import AppKit
import XCTest
@testable import justView

final class ViewerKeyboardShortcutsTests: XCTestCase {
  private func keyEvent(keyCode: UInt16, characters: String) -> NSEvent {
      NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: 0,
          context: nil,
          characters: characters,
          charactersIgnoringModifiers: characters,
          isARepeat: false,
          keyCode: keyCode
      )!
  }

  func testInfoKeyLatinI() {
      XCTAssertTrue(ViewerKeyboardShortcuts.shouldToggleInfo(keyEvent(keyCode: 34, characters: "i")))
  }

  func testInfoKeyCyrillicSh() {
      XCTAssertTrue(ViewerKeyboardShortcuts.shouldToggleInfo(keyEvent(keyCode: 34, characters: "ш")))
  }

  func testFullScreenKeyLatinF() {
      XCTAssertTrue(ViewerKeyboardShortcuts.shouldToggleFullScreen(keyEvent(keyCode: 3, characters: "f")))
  }

  func testFullScreenKeyCyrillicA() {
      XCTAssertTrue(ViewerKeyboardShortcuts.shouldToggleFullScreen(keyEvent(keyCode: 3, characters: "а")))
  }

  func testFullScreenKeyIgnoresCommand() {
      let event = NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: .command,
          timestamp: 0,
          windowNumber: 0,
          context: nil,
          characters: "f",
          charactersIgnoringModifiers: "f",
          isARepeat: false,
          keyCode: 3
      )!
      XCTAssertFalse(ViewerKeyboardShortcuts.shouldToggleFullScreen(event))
  }

  func testInfoKeyIgnoresCommand() {
      let event = NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: .command,
          timestamp: 0,
          windowNumber: 0,
          context: nil,
          characters: "i",
          charactersIgnoringModifiers: "i",
          isARepeat: false,
          keyCode: 34
      )!
      XCTAssertFalse(ViewerKeyboardShortcuts.shouldToggleInfo(event))
  }
}