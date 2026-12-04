//
//  RainbowMarqueeEdgeOverlay.swift
//  Pock
//

import Cocoa

/// Transparent pass-through view that renders a silky, seamless rounded-rect rainbow neon marquee
/// along the perimeter of the active Touch Bar using an even-odd hollow border clip.
private final class RainbowMarqueeEdgeView: NSView {

	var phase: CGFloat = 0 {
		didSet { needsDisplay = true }
	}
	var edgeAlpha: CGFloat = 1.0 {
		didSet { needsDisplay = true }
	}

	override var isFlipped: Bool { true }
	override var isOpaque: Bool { false }

	override func hitTest(_ point: NSPoint) -> NSView? {
		// Pass all touches straight through to underlying Touch Bar items.
		return nil
	}

	override func draw(_ dirtyRect: NSRect) {
		guard edgeAlpha > 0.01, bounds.width > 20, bounds.height > 10 else { return }

		// Two passes: soft outer glow (3.8pt) + crisp inner neon core (2.0pt).
		drawRing(inset: 0.3, thickness: 3.8, cornerRadius: 6.5, alpha: 0.34 * edgeAlpha)
		drawRing(inset: 0.8, thickness: 2.0, cornerRadius: 6.0, alpha: 0.98 * edgeAlpha)
	}

	private func drawRing(inset: CGFloat, thickness: CGFloat, cornerRadius: CGFloat, alpha: CGFloat) {
		let outerRect = bounds.insetBy(dx: inset, dy: inset)
		let innerRect = outerRect.insetBy(dx: thickness, dy: thickness)
		guard innerRect.width > 0, innerRect.height > 0 else { return }

		let ringPath = NSBezierPath()
		ringPath.windingRule = .evenOdd
		ringPath.appendRoundedRect(outerRect, xRadius: cornerRadius, yRadius: cornerRadius)
		let innerRadius = max(1.0, cornerRadius - thickness * 0.7)
		ringPath.appendRoundedRect(innerRect, xRadius: innerRadius, yRadius: innerRadius)

		NSGraphicsContext.saveGraphicsState()
		ringPath.addClip()

		let midY = bounds.midY
		let topRect = NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: midY - bounds.minY + 0.5)
		let bottomRect = NSRect(x: bounds.minX, y: midY - 0.5, width: bounds.width, height: bounds.maxY - midY + 0.5)

		// Top edge sweeps hue [0.0 -> 0.5] shifted by -phase (clockwise motion).
		// Bottom edge sweeps hue [1.0 -> 0.5] shifted by -phase so left (0.0 == 1.0) and right (0.5 == 0.5) join seamlessly!
		if let topGradient = makeRainbowGradient(startHue: 0.0, endHue: 0.5, alpha: alpha) {
			topGradient.draw(in: topRect, angle: 0)
		}
		if let bottomGradient = makeRainbowGradient(startHue: 1.0, endHue: 0.5, alpha: alpha) {
			bottomGradient.draw(in: bottomRect, angle: 0)
		}

		NSGraphicsContext.restoreGraphicsState()
	}

	private func makeRainbowGradient(startHue: CGFloat, endHue: CGFloat, alpha: CGFloat) -> NSGradient? {
		let steps = 12
		var colors: [NSColor] = []
		var locations: [CGFloat] = []
		colors.reserveCapacity(steps + 1)
		locations.reserveCapacity(steps + 1)

		for i in 0...steps {
			let t = CGFloat(i) / CGFloat(steps)
			let rawHue = startHue + (endHue - startHue) * t - phase
			var hue = rawHue.truncatingRemainder(dividingBy: 1.0)
			if hue < 0 { hue += 1.0 }
			colors.append(NSColor(calibratedHue: hue, saturation: 0.95, brightness: 1.0, alpha: alpha))
			locations.append(t)
		}
		return NSGradient(colors: colors, atLocations: locations, colorSpace: .deviceRGB)
	}
}

/// Manages the Touch Bar edge rainbow marquee animation when an AI generation finishes.
internal final class RainbowMarqueeEdgeOverlay {

	static let shared = RainbowMarqueeEdgeOverlay()

	private var overlayViews: [RainbowMarqueeEdgeView] = []
	private var timer: Timer?
	private var startTime: TimeInterval = 0
	private var totalDuration: TimeInterval = 6.0

	private init() {}

	/// Trigger a smooth flowing rainbow marquee along the outer edges of the currently visible Touch Bar.
	func trigger(duration: TimeInterval = 6.0) {
		DispatchQueue.main.async { [weak self] in
			self?.startAnimation(duration: duration)
		}
	}

	func stop() {
		DispatchQueue.main.async { [weak self] in
			self?.tearDown()
		}
	}

	private func startAnimation(duration: TimeInterval) {
		tearDown()

		let targets = activeTouchBarHostViews()
		guard !targets.isEmpty else { return }

		for host in targets {
			let view = RainbowMarqueeEdgeView(frame: host.bounds)
			view.autoresizingMask = [.width, .height]
			view.edgeAlpha = 0.0
			host.addSubview(view, positioned: .above, relativeTo: nil)
			overlayViews.append(view)
		}

		startTime = CACurrentMediaTime()
		totalDuration = max(1.5, duration)

		timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
			self?.tick()
		}
		if let timer = timer {
			RunLoop.main.add(timer, forMode: .common)
		}
	}

	private func tick() {
		let elapsed = CACurrentMediaTime() - startTime
		let fadeIn: TimeInterval = 0.25
		let fadeOut: TimeInterval = 0.65

		if elapsed >= totalDuration {
			tearDown()
			return
		}

		let alpha: CGFloat
		if elapsed < fadeIn {
			alpha = CGFloat(elapsed / fadeIn)
		} else if elapsed > totalDuration - fadeOut {
			alpha = CGFloat(max(0.0, (totalDuration - elapsed) / fadeOut))
		} else {
			alpha = 1.0
		}

		let phase = CGFloat((elapsed * 0.72).truncatingRemainder(dividingBy: 1.0))
		for view in overlayViews {
			if let superview = view.superview, view.frame != superview.bounds {
				view.frame = superview.bounds
			}
			view.phase = phase
			view.edgeAlpha = alpha
		}
	}

	private func tearDown() {
		timer?.invalidate()
		timer = nil
		for view in overlayViews {
			view.removeFromSuperview()
		}
		overlayViews.removeAll()
	}

	private func activeTouchBarHostViews() -> [NSView] {
		var result: [NSView] = []
		for case let view as NSView in NSFunctionRow._topLevelViews()
		where object_getClass(view) === NSClassFromString("NSFunctionRowBackgroundColorView") {
			if view.bounds.width > 100 && view.bounds.height > 10 {
				result.append(view)
			}
		}
		if let last = result.last {
			return [last]
		}
		return result
	}
}
