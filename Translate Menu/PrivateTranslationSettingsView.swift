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
import FoundationModels
import SwiftUI
import Translation

/// The "Translate on this Mac" part of Settings: on or off, the two languages, and whether
/// macOS has what it needs to translate between them.
@available(macOS 26.4, *)
final class PrivateTranslationSettingsView: NSStackView {
    private lazy var enabledCheckbox = NSButton(checkboxWithTitle: "Translate on this Mac (trial)",
                                                target: self, action: #selector(toggleEnabled))
    private let firstPopup = NSPopUpButton()
    private let secondPopup = NSPopUpButton()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private lazy var downloadButton = NSButton(title: "Get Languages…", target: self,
                                               action: #selector(requestDownload))
    private var downloadHost: NSView?
    private var statusTask: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 8

        enabledCheckbox.state = PrivateTranslationPreferences.isEnabled() ? .on : .off

        let explanation = NSTextField(wrappingLabelWithString:
            "Select text you can edit, then right-click → Services → “Replace with Translation”. "
            + "Text in one of these languages becomes the other, and it is not sent to Google.")
        explanation.font = .systemFont(ofSize: 11)
        explanation.textColor = .secondaryLabelColor

        for popup in [firstPopup, secondPopup] {
            popup.target = self
            popup.action = #selector(languageChanged)
            // A menu is as wide as its longest language name; two of those widen the window.
            popup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let languages = NSStackView(views: [firstPopup, NSTextField(labelWithString: "⇄"), secondPopup])
        firstPopup.widthAnchor.constraint(equalTo: secondPopup.widthAnchor).isActive = true

        // Without a width to wrap at, the long texts make the whole window wider.
        for label in [explanation, statusLabel] {
            label.preferredMaxLayoutWidth = 380
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        downloadButton.controlSize = .small
        downloadButton.isHidden = true

        for view in [enabledCheckbox, explanation, languages, statusLabel, downloadButton] {
            addArrangedSubview(view)
        }

        let pair = PrivateTranslationPreferences.pair()
        fill(with: [pair.first, pair.second], selecting: pair)
        Task { [weak self] in
            let supported = await PrivateTranslator.supportedLanguages()
            self?.fill(with: supported, selecting: PrivateTranslationPreferences.pair())
        }
        refreshStatus()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used: this view is built in code")
    }

    private func fill(with languages: [Locale.Language], selecting pair: LanguagePair) {
        // Keep the saved choice in the list even if macOS stops offering it, so that the
        // window never shows a language other than the one in use.
        let identifiers = Set((languages + [pair.first, pair.second]).map(\.minimalIdentifier))
        let named = identifiers
            .map { (identifier: $0, name: Locale.current.localizedString(forIdentifier: $0) ?? $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        for (popup, selected) in [(firstPopup, pair.first), (secondPopup, pair.second)] {
            popup.removeAllItems()
            for language in named {
                let item = NSMenuItem(title: language.name, action: nil, keyEquivalent: "")
                item.representedObject = language.identifier
                popup.menu?.addItem(item)
            }
            popup.selectItem(at: popup.indexOfItem(withRepresentedObject: selected.minimalIdentifier))
        }
    }

    @objc
    private func toggleEnabled() {
        PrivateTranslationPreferences.setEnabled(enabledCheckbox.state == .on)
    }

    @objc
    private func languageChanged(_ sender: NSPopUpButton) {
        guard let first = firstPopup.selectedItem?.representedObject as? String,
              let second = secondPopup.selectedItem?.representedObject as? String else { return }

        let old = PrivateTranslationPreferences.pair()
        var pair = LanguagePair(first: .init(identifier: first), second: .init(identifier: second))
        if pair.first.languageCode == pair.second.languageCode {
            // Choosing the language that the other side already has means "swap them".
            pair = sender === firstPopup
                ? LanguagePair(first: pair.first, second: old.first)
                : LanguagePair(first: old.second, second: pair.second)
            if pair.first.languageCode == pair.second.languageCode {
                // Two variants of one language, such as British and American English: undo.
                pair = old
            }
        }
        PrivateTranslationPreferences.setPair(pair)
        firstPopup.selectItem(at: firstPopup.indexOfItem(withRepresentedObject: pair.first.minimalIdentifier))
        secondPopup.selectItem(at: secondPopup.indexOfItem(withRepresentedObject: pair.second.minimalIdentifier))
        refreshStatus()
    }

    /// Also called each time the window opens, because languages are added in System Settings.
    func refreshStatus() {
        let pair = PrivateTranslationPreferences.pair()
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            let status = await PrivateTranslator.status(of: pair)
            guard !Task.isCancelled, let self else { return }
            switch status {
            case .installed:
                self.show("Ready.", canDownload: false)
            case .supported:
                self.show(Self.notReadyMessage, canDownload: true)
            case .unsupported:
                self.show("macOS can't translate between these two languages.", canDownload: false)
            @unknown default:
                self.show("macOS did not say whether these languages are ready.", canDownload: true)
            }
        }
    }

    /// Why the languages are missing, as far as macOS says. The translation uses the models of
    /// Apple Intelligence, which can be turned on and still be downloading.
    private static var notReadyMessage: String {
        switch SystemLanguageModel.default.availability {
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Not ready. Turn on Apple Intelligence in System Settings, or get the languages here."
        case .unavailable(.modelNotReady):
            return "Not ready. macOS has not finished preparing Apple Intelligence. Wait, or get the languages here."
        default:
            return "Not ready. Get the languages here."
        }
    }

    private func show(_ message: String, canDownload: Bool) {
        statusLabel.stringValue = message
        downloadButton.isHidden = !canDownload
    }

    /// Only a session that comes from SwiftUI may ask to download languages, so this adds an
    /// invisible SwiftUI view whose one job is to make macOS show its own download window.
    @objc
    private func requestDownload() {
        downloadHost?.removeFromSuperview()
        let request = LanguageDownloadRequest(pair: PrivateTranslationPreferences.pair()) { [weak self] error in
            self?.downloadHost?.removeFromSuperview()
            self?.downloadHost = nil
            if let error {
                self?.show("The languages could not be added: \(error.localizedDescription)", canDownload: true)
            } else {
                self?.refreshStatus()
            }
        }
        let host = NSHostingView(rootView: request)
        addSubview(host)
        downloadHost = host
    }
}

@available(macOS 26.4, *)
private struct LanguageDownloadRequest: View {
    let pair: LanguagePair
    let completion: @MainActor (Error?) -> Void

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .translationTask(source: pair.first, target: pair.second,
                             preferredStrategy: PrivateTranslator.strategy) { session in
                do {
                    try await session.prepareTranslation()
                    completion(nil)
                } catch {
                    completion(error)
                }
            }
    }
}
