import AppKit
import ApplicationServices
import IOKit.pwr_mgt

/// Locking, unlocking and checking the screen.
enum Screen {
    /// True while the lock screen is shown.
    static var isLocked: Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
    }

    /// Locks the screen right away (the same as Control-Command-Q).
    @discardableResult
    static func lock() -> Bool {
        // macOS's own "Lock Screen" function. It needs no permissions.
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
           let symbol = dlsym(handle, "SACLockScreenImmediate") {
            typealias LockFunction = @convention(c) () -> Int32
            _ = unsafeBitCast(symbol, to: LockFunction.self)()
            return true
        }
        // Fallback: press Control-Command-Q (needs the Accessibility permission).
        guard hasAccessibility else { return false }
        let src = CGEventSource(stateID: .hidSystemState)
        let flags: CGEventFlags = [.maskControl, .maskCommand]
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 12, keyDown: down)   // 12 = Q
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
        return true
    }

    /// Wakes the display and types the password on the lock screen, then Return.
    /// Runs on the calling thread (takes ~1.5 s) - call it off the main thread.
    /// Does nothing unless the lock screen is shown, so the password never goes into an app.
    static func unlock(password: String) -> Bool {
        guard isLocked, hasAccessibility else { return false }
        var assertion: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("MacLocker unlock" as CFString, kIOPMUserActiveLocal, &assertion)
        defer { IOPMAssertionRelease(assertion) }
        usleep(1_200_000)   // let the display wake and the password field appear
        guard isLocked else { return true }

        let src = CGEventSource(stateID: .hidSystemState)
        for unit in password.utf16 {
            guard isLocked else { return true }
            var char = unit
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)
                e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &char)
                e?.post(tap: .cghidEventTap)
            }
            usleep(15_000)
        }
        for down in [true, false] {
            CGEvent(keyboardEventSource: src, virtualKey: 36, keyDown: down)?.post(tap: .cghidEventTap)   // Return
        }
        return true
    }

    /// Typing the password needs System Settings > Privacy & Security > Accessibility.
    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// Shows the macOS prompt that adds MacLocker to the Accessibility list.
    static func askForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
