/*
* Copyright (c) 2015 Adrián Moreno Peña
* Permission is hereby granted, free of charge, to any person obtaining a copy
* of this software and associated documentation files (the "Software"), to deal
* in the Software without restriction, including without limitation the rights
* to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
* copies of the Software, and to permit persons to whom the Software is
* furnished to do so, subject to the following conditions:
*
* The above copyright notice and this permission notice shall be included in
* all copies or substantial portions of the Software.
*
* THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
* IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
* FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
* AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
* LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
* OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
* THE SOFTWARE.
*/

import Cocoa
import Translation

/// Handles the "Replace with Translation" service: macOS hands over the selection, waits,
/// and puts the answer in its place. It needs no Accessibility permission and works inside
/// the App Sandbox, because the app never touches the other app's text itself.
final class ReplaceSelectionService {
    /// macOS gives up on a service after 30 seconds. Stop before that, to explain what happened.
    private static let timeout: TimeInterval = 25

    private var isBusy = false

    /// The translation of the selection, or an error with a message for the user.
    func translation(of pasteboard: NSPasteboard) throws -> String {
        guard #available(macOS 26.4, *) else { throw Failure.needsNewerSystem }
        guard PrivateTranslationPreferences.isEnabled() else { throw Failure.turnedOff }
        guard let text = PasteboardText.read(from: pasteboard) else { throw Failure.noText }
        // The run loop keeps going while this waits, so a second request can arrive meanwhile.
        guard !isBusy else { throw Failure.busy }

        isBusy = true
        defer { isBusy = false }

        let pair = PrivateTranslationPreferences.pair()
        var result: Result<String, Error>?
        let task = Task { @MainActor in
            do {
                result = .success(try await PrivateTranslator.translate(text, using: pair))
            } catch {
                result = .failure(error)
            }
        }

        // A service has to answer before it returns, but the translation is asynchronous. Turn
        // the run loop instead of blocking on a semaphore: the task above and the framework
        // may both need the main thread.
        let deadline = Date(timeIntervalSinceNow: Self.timeout)
        while result == nil && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }

        guard let result else {
            task.cancel()
            throw Failure.tooSlow
        }
        do {
            return try result.get()
        } catch {
            NSLog("ReplaceSelectionService: \(error)")
            throw Failure.translationFailed(error.localizedDescription)
        }
    }

    /// The selection stays as it was, so say why. Shown after the service has returned:
    /// an alert during the call would leave the other app waiting for it.
    func present(_ error: Error) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "The text was not translated"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    enum Failure: LocalizedError, Equatable {
        case needsNewerSystem
        case turnedOff
        case noText
        case busy
        case tooSlow
        case translationFailed(String)

        var errorDescription: String? {
            switch self {
            case .needsNewerSystem:
                return "Replacing text with a translation needs macOS 26.4 or later."
            case .turnedOff:
                return "Turn on “Translate on this Mac” in the Settings of Translate Menu first."
            case .noText:
                return "The selection has no text that can be read."
            case .busy:
                return "Another translation is still running."
            case .tooSlow:
                return "It took too long. Try a shorter selection."
            case .translationFailed(let reason):
                return "\(reason)\n\nCheck in the Settings of Translate Menu that both languages are ready."
            }
        }
    }
}
