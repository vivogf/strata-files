import AppKit

/// The address row's Transfers control, shown while the toolbar is hidden: the toolbar item's ring, tooltip and
/// hiding for the window's own queue. A click opens the Transfers window, as the toolbar item's popover does.
final class TransfersButton: NSButton {
    private(set) var indicator: TransferIndicator?
    private var queue: TransferQueue?

    init() {
        super.init(frame: .zero)
        title = ""
        bezelStyle = .accessoryBarAction
        imagePosition = .imageOnly
        setAccessibilityLabel(TransfersToolbarItem.localizedLabel)
        action = #selector(BrowserWindowController.showTransfers(_:))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func observe(_ queue: TransferQueue) {
        guard self.queue == nil else { return }
        self.queue = queue
        NotificationCenter.default.addObserver(self, selector: #selector(queueChanged), name: TransferQueue.didChangeNotification,
                                               object: queue)
        refresh()
    }

    @objc private func queueChanged() {
        refresh()
    }

    private func refresh() {
        guard let queue else { return }
        let shown = TransferIndicator(queue)
        if shown.ring != indicator?.ring { image = TransferRing.image(shown.ring) }
        toolTip = shown.toolTip
        image?.accessibilityDescription = shown.toolTip
        isHidden = shown.isHidden
        indicator = shown
    }
}
