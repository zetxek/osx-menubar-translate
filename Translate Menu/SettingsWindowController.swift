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

/// The Settings window. Built in code rather than a xib: it is one row, and the recorder
/// is a custom view that a xib could not describe anyway.
///
/// Owns no behaviour of its own — it wires the recorder to persistence and to the caller's
/// re-registration, and reports back whatever that returns.
final class SettingsWindowController: NSWindowController {
    /// Asked to apply a newly recorded shortcut. Returns an error message to display, or
    /// nil on success. The controller doesn't know how registration works; it just shows
    /// the outcome.
    private let applyShortcut: (GlobalShortcut) -> String?
    /// Asked to remove the shortcut entirely.
    private let clearShortcut: () -> Void

    private let recorder = ShortcutRecorderView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let servicesButton = NSButton(title: "Open Keyboard Settings", target: nil, action: nil)
    /// Refreshes the on-device translation section, on the systems that have it
    private var refreshPrivateTranslation: (() -> Void)?

    init(shortcut: GlobalShortcut?,
         initialError: String? = nil,
         applyShortcut: @escaping (GlobalShortcut) -> String?,
         clearShortcut: @escaping () -> Void) {
        self.applyShortcut = applyShortcut
        self.clearShortcut = clearShortcut

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 250),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)

        recorder.shortcut = shortcut
        buildLayout()
        // Surfaces a shortcut that was saved but failed to register at launch — e.g.
        // another app has since claimed the combination. Without this the window would
        // show the old shortcut as if it were live, with nothing registered behind it.
        refreshStatus(message: initialError, isError: initialError != nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used — this window is built in code")
    }

    private func buildLayout() {
        guard let contentView = window?.contentView else { return }

        let title = NSTextField(labelWithString: "Global shortcut")
        title.font = .boldSystemFont(ofSize: 13)

        let explanation = NSTextField(labelWithString: "Opens the translate window from any app.")
        explanation.font = .systemFont(ofSize: 11)
        explanation.textColor = .secondaryLabelColor

        recorder.onRecord = { [weak self] shortcut in
            guard let self else { return }
            if let error = self.applyShortcut(shortcut) {
                // Registration failed. Show the reason and drop the field back to whatever
                // is actually registered, so the UI never claims a shortcut that isn't live.
                self.refreshStatus(message: error, isError: true)
                self.recorder.shortcut = GlobalShortcut.load()
            } else {
                self.refreshStatus(message: nil)
            }
        }

        let clearButton = NSButton(title: "Clear", target: self, action: #selector(clear))
        clearButton.bezelStyle = .rounded

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 2

        let selectionTitle = NSTextField(labelWithString: "Translate a selection")
        selectionTitle.font = .boldSystemFont(ofSize: 13)

        // No checkbox and no permission here on purpose. This used to offer to read the
        // selection over the Accessibility API, which the App Sandbox blocks however the
        // user answers the permission prompt (#21). The Services entry does the same job
        // with the system handing us the text, so the only thing left to configure is the
        // keyboard shortcut — and that lives in System Settings, not here.
        let selectionExplanation = NSTextField(wrappingLabelWithString:
            "Select text in any app, then right-click → Services → “Translate in MenuTranslate”. "
            + "To do it from the keyboard, give that service a shortcut under "
            + "Keyboard Shortcuts → Services.")
        selectionExplanation.font = .systemFont(ofSize: 11)
        selectionExplanation.textColor = .secondaryLabelColor

        servicesButton.target = self
        servicesButton.action = #selector(openKeyboardSettings)
        servicesButton.bezelStyle = .rounded
        servicesButton.controlSize = .small

        let divider = NSBox()
        divider.boxType = .separator

        let views: [NSView] = [title, explanation, recorder, clearButton, statusLabel,
                               divider, selectionTitle, selectionExplanation, servicesButton]
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(view)
        }

        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            title.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),

            explanation.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            explanation.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),

            recorder.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            recorder.topAnchor.constraint(equalTo: explanation.bottomAnchor, constant: 12),
            recorder.widthAnchor.constraint(equalToConstant: 180),
            recorder.heightAnchor.constraint(equalToConstant: 28),

            clearButton.leadingAnchor.constraint(equalTo: recorder.trailingAnchor, constant: 8),
            clearButton.centerYAnchor.constraint(equalTo: recorder.centerYAnchor),

            statusLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            statusLabel.topAnchor.constraint(equalTo: recorder.bottomAnchor, constant: 10),

            divider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            divider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            divider.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 12),

            selectionTitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            selectionTitle.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 12),

            selectionExplanation.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            selectionExplanation.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            selectionExplanation.topAnchor.constraint(equalTo: selectionTitle.bottomAnchor, constant: 4),

            servicesButton.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            servicesButton.topAnchor.constraint(equalTo: selectionExplanation.bottomAnchor, constant: 8),
        ])

        if #available(macOS 26.4, *) {
            addPrivateTranslationSection(to: contentView)
        }
    }

    @available(macOS 26.4, *)
    private func addPrivateTranslationSection(to contentView: NSView) {
        let divider = NSBox()
        divider.boxType = .separator
        let section = PrivateTranslationSettingsView()
        refreshPrivateTranslation = { [weak section] in section?.refreshStatus() }

        for view in [divider, section] {
            view.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(view)
        }
        NSLayoutConstraint.activate([
            divider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            divider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            divider.topAnchor.constraint(equalTo: servicesButton.bottomAnchor, constant: 16),

            section.leadingAnchor.constraint(equalTo: divider.leadingAnchor),
            section.trailingAnchor.constraint(equalTo: divider.trailingAnchor),
            section.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 12),
            section.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -20),
        ])
        window?.setContentSize(NSSize(width: 420, height: 450))
        window?.center()
    }

    /// Opens Keyboard settings, where "Keyboard Shortcuts… → Services" is the place to put
    /// a shortcut on the Translate service. macOS offers no deeper link than the pane
    /// itself, hence the wording in the label above.
    @objc
    private func openKeyboardSettings() {
        // Ventura replaced System Preferences' pane identifiers with its own. The new one
        // silently opens nothing on macOS 12, which this app still supports, so pick by
        // version rather than shipping a button that does nothing for those users.
        let pane: String
        if #available(macOS 13.0, *) {
            pane = "com.apple.Keyboard-Settings.extension"
        } else {
            pane = "com.apple.preference.keyboard"
        }
        guard let url = URL(string: "x-apple.systempreferences:\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc
    private func clear() {
        clearShortcut()
        recorder.shortcut = nil
        refreshStatus(message: nil)
    }

    private func refreshStatus(message: String?, isError: Bool = false) {
        if let message {
            statusLabel.stringValue = message
            statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
        } else if recorder.shortcut == nil {
            statusLabel.stringValue = "No shortcut set."
            statusLabel.textColor = .secondaryLabelColor
        } else {
            statusLabel.stringValue = ""
        }
    }

    /// Shows the window and brings it forward.
    ///
    /// Getting this in front is fiddlier than it looks. A menu bar app is not the active
    /// app, so the window opens behind whatever the user was in unless we activate first —
    /// and `activate(ignoringOtherApps:)` has had no effect since macOS 14, so relying on
    /// it alone means the window opens invisibly behind the browser. Hence all three:
    /// the modern activate on 14+, the old one below it, and orderFrontRegardless() to
    /// force the window up even if activation is refused (which is what the popover does).
    func present() {
        refreshPrivateTranslation?()
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}
