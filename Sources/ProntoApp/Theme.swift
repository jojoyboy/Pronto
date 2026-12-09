import AppKit

enum ProntoTheme {
    static func isDark(_ view: NSView? = nil) -> Bool {
        let appearance = view?.effectiveAppearance ?? NSApp.effectiveAppearance
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func background(_ view: NSView? = nil) -> NSColor {
        isDark(view) ? NSColor(hex: "#170F17") : NSColor(hex: "#FFF8EF")
    }

    static func cardBackground(_ view: NSView? = nil) -> NSColor {
        isDark(view) ? NSColor(hex: "#231723") : NSColor(hex: "#FFFFFF")
    }

    static func cardHover(_ view: NSView? = nil) -> NSColor {
        isDark(view) ? NSColor(hex: "#2B1D2B") : NSColor(hex: "#FFFDF9")
    }

    static func cardTint(_ view: NSView? = nil) -> NSColor {
        isDark(view) ? NSColor(hex: "#2C1D2B") : NSColor(hex: "#FDF1E4")
    }

    static var increaseContrast: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    static var reduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    static func subtleBorder(_ view: NSView? = nil) -> NSColor {
        let baseAlpha: CGFloat = increaseContrast ? 0.28 : (isDark(view) ? 0.11 : 0.09)
        return isDark(view) ? NSColor.white.withAlphaComponent(baseAlpha) : NSColor(hex: "#1D1410").withAlphaComponent(baseAlpha)
    }

    static func primaryText(_ view: NSView? = nil) -> NSColor {
        isDark(view) ? NSColor(hex: "#FFF3EA") : NSColor(hex: "#1D1410")
    }

    static func secondaryText(_ view: NSView? = nil) -> NSColor {
        let alpha: CGFloat = increaseContrast ? 0.85 : (isDark(view) ? 0.62 : 0.56)
        return isDark(view) ? NSColor(hex: "#FFF3EA").withAlphaComponent(alpha) : NSColor(hex: "#1D1410").withAlphaComponent(alpha)
    }

    static let accent = NSColor(hex: "#FF613D")
    static let mint = NSColor(hex: "#30D158")
    static let sky = NSColor(hex: "#0A84FF")
    static let lilac = NSColor(hex: "#BF5AF2")
    static let overdueRed = NSColor(hex: "#FF453A")
    static let amber = NSColor(hex: "#FF9F0A")
}

extension NSColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        if cleaned.count == 6 {
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        } else {
            (r, g, b) = (10, 132, 255)
        }
        self.init(
            srgbRed: CGFloat(r) / 255.0,
            green: CGFloat(g) / 255.0,
            blue: CGFloat(b) / 255.0,
            alpha: 1.0
        )
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class HairlineDivider: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 1).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        ProntoTheme.subtleBorder(self).setFill()
        bounds.fill()
    }
}

final class StyledBoxView: NSView {
    var fillColor: NSColor = .clear { didSet { needsDisplay = true } }
    var borderColor: NSColor = .clear { didSet { needsDisplay = true } }
    var borderWidth: CGFloat = 1 { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 10 { didSet { needsDisplay = true } }
    var dashedBorder: Bool = false { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: borderWidth * 0.5, dy: borderWidth * 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
        fillColor.setFill()
        path.fill()

        if borderWidth > 0 && borderColor.alphaComponent > 0 {
            borderColor.setStroke()
            path.lineWidth = borderWidth
            if dashedBorder {
                let pattern: [CGFloat] = [4, 3]
                path.setLineDash(pattern, count: 2, phase: 0)
            }
            path.stroke()
        }
    }
}

/// Crisp capsule/pill button with optional SF Symbol icon, tinted or solid fill, and hover highlight.
final class PillButton: NSView {
    var onClick: (() -> Void)?
    var fillColor: NSColor = .clear { didSet { needsDisplay = true } }
    var hoverColor: NSColor? { didSet { needsDisplay = true } }
    var borderColor: NSColor = .clear { didSet { needsDisplay = true } }
    var borderWidth: CGFloat = 0 { didSet { needsDisplay = true } }
    var textColor: NSColor = .labelColor {
        didSet {
            titleLabel.textColor = textColor
            iconView.contentTintColor = textColor
        }
    }
    var cornerRadius: CGFloat? { didSet { needsDisplay = true } }

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let stack = NSStackView()
    private var isHovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(
        title: String = "",
        symbolName: String? = nil,
        symbolSize: CGFloat = 10.5,
        font: NSFont = .systemFont(ofSize: 11, weight: .semibold),
        horizontalPadding: CGFloat = 8,
        verticalPadding: CGFloat = 4,
        truncatesTitle: Bool = false
    ) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: verticalPadding),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -verticalPadding),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalPadding)
        ])

        if let symbolName, let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
            iconView.image = img
            iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
            iconView.setContentHuggingPriority(.required, for: .horizontal)
            iconView.setContentCompressionResistancePriority(.required, for: .horizontal)
            stack.addArrangedSubview(iconView)
        }

        if !title.isEmpty {
            titleLabel.stringValue = title
            titleLabel.font = font
            titleLabel.lineBreakMode = .byTruncatingTail
            titleLabel.setContentHuggingPriority(truncatesTitle ? .init(1) : .required, for: .horizontal)
            titleLabel.setContentCompressionResistancePriority(truncatesTitle ? .defaultLow : .required, for: .horizontal)
            stack.addArrangedSubview(titleLabel)
        }

        setContentHuggingPriority(truncatesTitle ? .init(1) : .required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(truncatesTitle ? .defaultLow : .required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setTitle(_ title: String) {
        titleLabel.stringValue = title
    }

    func setFont(_ font: NSFont) {
        titleLabel.font = font
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func mouseDown(with event: NSEvent) {
        // Consume mouseDown so parent row views do not initiate drags or row clicks.
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if bounds.contains(pt) {
            onClick?()
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? {
        titleLabel.stringValue.isEmpty ? toolTip : titleLabel.stringValue
    }
    override func accessibilityHelp() -> String? { toolTip }
    override func accessibilityPerformPress() -> Bool {
        guard let onClick else { return false }
        onClick()
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = cornerRadius ?? (bounds.height * 0.5)
        let rect = bounds.insetBy(dx: borderWidth * 0.5, dy: borderWidth * 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
        let baseFill = isHovered ? (hoverColor ?? fillColor.blended(withFraction: 0.12, of: .labelColor) ?? fillColor) : fillColor
        baseFill.setFill()
        path.fill()
        if borderWidth > 0 && borderColor.alphaComponent > 0 {
            borderColor.setStroke()
            path.lineWidth = borderWidth
            path.stroke()
        }
    }
}
