// ShareViewController.swift
// Share-extension principal class: records a "share" usage event for each shared
// photo/video in the App-Group database, matching images to library assets by
// perceptual hash. Programmatic UI only (no storyboard).

import UIKit
import SwiftData
import ImageIO
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {

    // MARK: UI

    private let cardView = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
    private let iconView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let copyButton = UIButton(configuration: .bordered())
    private let doneButton = UIButton(configuration: .borderedProminent())

    // MARK: State

    private var container: ModelContainer?
    private var firstImageData: Data?
    private var hasCompleted = false
    private var autoCompleteWorkItem: DispatchWorkItem?
    private let stateLock = NSLock()

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        container = try? SharedStore.makeContainer()
        buildUI()
        processAttachments()
    }

    // MARK: UI construction

    private func buildUI() {
        view.backgroundColor = UIColor.black.withAlphaComponent(0.35)

        cardView.layer.cornerRadius = 22
        cardView.layer.cornerCurve = .continuous
        cardView.clipsToBounds = true
        cardView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cardView)

        titleLabel.text = "PhotoPulse"
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.textAlignment = .center

        iconView.image = UIImage(systemName: "bolt.heart.fill")
        iconView.tintColor = .systemPink
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.heightAnchor.constraint(equalToConstant: 44).isActive = true

        spinner.startAnimating()

        statusLabel.text = "Recording share…"
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.textColor = .secondaryLabel
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        copyButton.configuration?.title = "Copy Image"
        copyButton.configuration?.image = UIImage(systemName: "doc.on.doc")
        copyButton.configuration?.imagePadding = 6
        copyButton.isHidden = true
        copyButton.addTarget(self, action: #selector(copyFirstImage), for: .touchUpInside)

        doneButton.configuration?.title = "Done"
        doneButton.isEnabled = false
        doneButton.addTarget(self, action: #selector(finishTapped), for: .touchUpInside)

        let cancelButton = UIButton(type: .close)
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        cancelButton.accessibilityLabel = "Cancel"

        let stack = UIStackView(arrangedSubviews: [
            titleLabel, iconView, spinner, statusLabel, copyButton, doneButton,
        ])
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        cardView.contentView.addSubview(stack)

        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cardView.contentView.addSubview(cancelButton)

        NSLayoutConstraint.activate([
            cardView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cardView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            cardView.widthAnchor.constraint(equalToConstant: 300),

            stack.topAnchor.constraint(equalTo: cardView.contentView.topAnchor, constant: 22),
            stack.leadingAnchor.constraint(equalTo: cardView.contentView.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: cardView.contentView.trailingAnchor, constant: -22),
            stack.bottomAnchor.constraint(equalTo: cardView.contentView.bottomAnchor, constant: -22),

            cancelButton.topAnchor.constraint(equalTo: cardView.contentView.topAnchor, constant: 10),
            cancelButton.trailingAnchor.constraint(equalTo: cardView.contentView.trailingAnchor, constant: -10),
        ])
    }

    // MARK: Attachment processing

    /// Outcome of loading one attachment: a perceptual hash for images (nil when
    /// hashing failed), or the explicit `unhashable` case for videos.
    private enum ItemResult {
        case imageHash(UInt64?)
        case unhashable
    }

    private func processAttachments() {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }
            .prefix(10)

        guard !providers.isEmpty else {
            showResult(trackedCount: 0)
            return
        }

        var results: [ItemResult] = []
        let group = DispatchGroup()

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                group.enter()
                loadImageData(from: provider) { [weak self] data in
                    guard let self else {
                        group.leave()
                        return
                    }
                    // Hash inside the callback so the full-size data is released
                    // immediately (extension memory limit is tight). Keep only the
                    // first image's bytes for the Copy button.
                    let hash = data.flatMap { PerceptualHash.dHash(forImageData: $0) }
                    self.stateLock.lock()
                    if self.firstImageData == nil, let data {
                        self.firstImageData = data
                    }
                    results.append(.imageHash(hash))
                    self.stateLock.unlock()
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                stateLock.lock()
                results.append(.unhashable)
                stateLock.unlock()
            }
        }

        group.notify(queue: DispatchQueue.global(qos: .userInitiated)) { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let collected = results
            self.stateLock.unlock()

            self.logEvents(for: collected)

            DispatchQueue.main.async {
                self.showResult(trackedCount: collected.count)
            }
        }
    }

    /// Prefers an in-memory data representation; falls back to the file
    /// representation, reading the bytes INSIDE the handler (the temporary URL is
    /// invalid once the completion handler returns).
    private func loadImageData(from provider: NSItemProvider, completion: @escaping (Data?) -> Void) {
        let identifier = UTType.image.identifier
        provider.loadDataRepresentation(forTypeIdentifier: identifier) { data, _ in
            if let data {
                completion(data)
                return
            }
            provider.loadFileRepresentation(forTypeIdentifier: identifier) { url, _ in
                let fileData = url.flatMap { try? Data(contentsOf: $0) }
                completion(fileData)
            }
        }
    }

    /// Runs off-main: creates a fresh ModelContext (contexts are not thread-safe),
    /// matches each item, and logs a share event. Silently no-ops when the App
    /// Group container is unavailable (e.g. entitlements not configured yet).
    private func logEvents(for results: [ItemResult]) {
        guard let container else { return }
        let context = ModelContext(container)
        let matcher = AssetMatcher(context: context)
        let logger = UsageEventLogger(context: context)

        for result in results {
            let identifier: String
            switch result {
            case .imageHash(let hash):
                identifier = matcher.matchIdentifier(forHash: hash)
            case .unhashable:
                identifier = matcher.matchIdentifier(forHash: nil)
            }
            logger.log(.share, assetLocalIdentifier: identifier)
        }
    }

    // MARK: Result UI

    private func showResult(trackedCount: Int) {
        spinner.stopAnimating()
        spinner.isHidden = true

        iconView.image = UIImage(systemName: "checkmark.circle.fill")
        iconView.tintColor = .systemGreen

        if container == nil {
            statusLabel.text = "Couldn't reach the shared database. Open PhotoPulse once, then try again."
        } else if trackedCount == 0 {
            statusLabel.text = "Nothing to track in this share."
        } else {
            statusLabel.text = trackedCount == 1
                ? "Share tracked. PhotoPulse recorded this so the photo stays protected from cleanup."
                : "Share tracked. PhotoPulse recorded \(trackedCount) items so they stay protected from cleanup."
        }

        stateLock.lock()
        let hasImage = firstImageData != nil
        stateLock.unlock()
        copyButton.isHidden = !hasImage
        doneButton.isEnabled = true

        UIAccessibility.post(notification: .announcement, argument: statusLabel.text)
        scheduleAutoComplete(after: 1.4)
    }

    private func scheduleAutoComplete(after delay: TimeInterval) {
        autoCompleteWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.complete()
        }
        autoCompleteWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    // MARK: Actions

    @objc private func copyFirstImage() {
        stateLock.lock()
        let data = firstImageData
        stateLock.unlock()
        guard let data else { return }

        // Use the image's real UTI (e.g. public.jpeg) so paste targets accept it;
        // fall back to the abstract image type if the format can't be sniffed.
        var pasteboardType = UTType.image.identifier
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let uti = CGImageSourceGetType(source) {
            pasteboardType = uti as String
        }
        UIPasteboard.general.setData(data, forPasteboardType: pasteboardType)
        statusLabel.text = "Copied — paste it anywhere."
        // Give the user a moment before auto-dismissing.
        scheduleAutoComplete(after: 2.0)
    }

    @objc private func finishTapped() {
        complete()
    }

    @objc private func cancelTapped() {
        guard !hasCompleted else { return }
        hasCompleted = true
        autoCompleteWorkItem?.cancel()
        extensionContext?.cancelRequest(
            withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
        )
    }

    private func complete() {
        guard !hasCompleted else { return }
        hasCompleted = true
        autoCompleteWorkItem?.cancel()
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }
}
