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

  func testBackspaceMovesToTrash() {
      XCTAssertTrue(ViewerKeyboardShortcuts.shouldMoveCurrentToTrash(keyEvent(keyCode: 51, characters: "\u{8}")))
  }

  func testBackspaceTrashIgnoresCommandAndShift() {
      let modifierSets: [NSEvent.ModifierFlags] = [.command, .shift, [.control, .option]]
      for flags in modifierSets {
          let event = NSEvent.keyEvent(
              with: .keyDown,
              location: .zero,
              modifierFlags: flags,
              timestamp: 0,
              windowNumber: 0,
              context: nil,
              characters: "\u{8}",
              charactersIgnoringModifiers: "\u{8}",
              isARepeat: false,
              keyCode: 51
          )!
          XCTAssertFalse(ViewerKeyboardShortcuts.shouldMoveCurrentToTrash(event))
      }
  }

  func testEscapeKeyPlain() {
      XCTAssertTrue(ViewerKeyboardShortcuts.isEscapeKey(keyEvent(keyCode: 53, characters: "\u{1b}")))
  }

  func testEscapeKeyIgnoresModifiers() {
      let modifierSets: [NSEvent.ModifierFlags] = [.command, .shift, [.control, .option]]
      for flags in modifierSets {
          let event = NSEvent.keyEvent(
              with: .keyDown,
              location: .zero,
              modifierFlags: flags,
              timestamp: 0,
              windowNumber: 0,
              context: nil,
              characters: "\u{1b}",
              charactersIgnoringModifiers: "\u{1b}",
              isARepeat: false,
              keyCode: 53
          )!
          XCTAssertFalse(ViewerKeyboardShortcuts.isEscapeKey(event))
      }
  }

  func testEscapeLeavesFullScreenRegardlessOfInfo() {
      for info in [true, false] {
          XCTAssertEqual(
              ViewerKeyboardShortcuts.escapeAction(infoVisible: info, sheetAttached: false, fullScreen: true),
              .exitFullScreen
          )
      }
      XCTAssertEqual(
          ViewerKeyboardShortcuts.escapeAction(infoVisible: false, sheetAttached: true, fullScreen: true),
          .passThrough
      )
  }

  func testEscapeClosesInfoFirst() {
      XCTAssertEqual(
          ViewerKeyboardShortcuts.escapeAction(infoVisible: true, sheetAttached: false),
          .closeInfo
      )
  }

  func testEscapeClosesWindowWhenInfoHidden() {
      XCTAssertEqual(
          ViewerKeyboardShortcuts.escapeAction(infoVisible: false, sheetAttached: false),
          .closeWindow
      )
  }

  func testEscapeDoesNotCloseWindowWithAttachedSheet() {
      XCTAssertEqual(
          ViewerKeyboardShortcuts.escapeAction(infoVisible: false, sheetAttached: true),
          .passThrough
      )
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