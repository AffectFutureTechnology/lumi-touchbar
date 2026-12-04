//
//  RainbowMarqueeEdgeOverlay.swift
//  Pock
//

import Cocoa

/// Colors of one marquee: a cyclic list of stops that flows around the Touch Bar.
internal struct MarqueePalette {
	/// One cycle of stops; the last one blends back into the first.
	let colors: [NSColor]
	/// Banded palettes hold each color before blending into the next (Google's four blocks).
	let banded: Bool

	static let rainbow = MarqueePalette(
		colors: (0..<12).map { NSColor(calibratedHue: CGFloat($0) / 12.0, saturation: 0.95, brightness: 1.0, alpha: 1.0) },
		banded: false)

	/// Builds the gradient for two full cycles (u in 0...2), so a shifted copy always covers the bar.
	fileprivate func makeTwoCycleGradient() -> NSGradient? {
		guard !colors.isEmpty else { return nil }
		var stops: [NSColor] = []
		var locations: [CGFloat] = []
		let n = colors.count
		for cycle in 0..<2 {
			for (i, color) in colors.enumerated() {
				let start = (CGFloat(cycle) + CGFloat(i) / CGFloat(n)) / 2.0
				stops.append(color); locations.append(start)
				if banded {
					stops.append(color); locations.append(start + 0.62 / CGFloat(n) / 2.0)
				}
			}
		}
		stops.append(colors[0]); locations.append(1.0)
		let rgb = stops.map { $0.usingColorSpace(.deviceRGB) ?? $0 }
		return NSGradient(colors: rgb, atLocations: locations, colorSpace: .deviceRGB)
	}
}

/// Transparent pass-through view that renders a seamless rounded-rect neon marquee
/// along the perimeter of the active Touch Bar using an even-odd hollow border clip.
private final class RainbowMarqueeEdgeView: NSView {

	var phase: CGFloat = 0 {
		didSet { needsDisplay = true }
	}
	var edgeAlpha: CGFloat = 1.0 {
		didSet { needsDisplay = true }
	}
	/// Built once per trigger and reused every frame; only its position moves.
	var gradient: NSGradient? = MarqueePalette.rainbow.makeTwoCycleGradient() {
		didSet { needsDisplay = true }
	}

	override var isFlipped: Bool { true }
	override var isOpaque: Bool { false }

	override func hitTest(_ point: NSPoint) -> NSView? {
		// Pass all touches straight through to underlying Touch Bar items.
		return nil
	}

	override func draw(_ dirtyRect: NSRect) {
		guard edgeAlpha > 0.01, bounds.width > 20, bounds.height > 10, let gradient = gradient else { return }

		// Two passes: soft outer glow (3.8pt) + crisp inner neon core (2.0pt).
		drawRing(gradient, inset: 0.3, thickness: 3.8, cornerRadius: 6.5, alpha: 0.34 * edgeAlpha)
		drawRing(gradient, inset: 0.8, thickness: 2.0, cornerRadius: 6.0, alpha: 0.98 * edgeAlpha)
	}

	private func drawRing(_ gradient: NSGradient, inset: CGFloat, thickness: CGFloat, cornerRadius: CGFloat, alpha: CGFloat) {
		let outerRect = bounds.insetBy(dx: inset, dy: inset)
		let innerRect = outerRect.insetBy(dx: thickness, dy: thickness)
		guard innerRect.width > 0, innerRect.height > 0, let context = NSGraphicsContext.current?.cgContext else { return }

		let ringPath = NSBezierPath()
		ringPath.windingRule = .evenOdd
		ringPath.appendRoundedRect(outerRect, xRadius: cornerRadius, yRadius: cornerRadius)
		let innerRadius = max(1.0, cornerRadius - thickness * 0.7)
		ringPath.appendRoundedRect(innerRect, xRadius: innerRadius, yRadius: innerRadius)

		NSGraphicsContext.saveGraphicsState()
		ringPath.addClip()
		context.setAlpha(alpha)

		let w = bounds.width
		let midY = bounds.midY
		let topRect = NSRect(x: bounds.minX, y: bounds.minY, width: w, height: midY - bounds.minY + 0.5)
		let bottomRect = NSRect(x: bounds.minX, y: midY - 0.5, width: w, height: bounds.maxY - midY + 0.5)
		let options: NSGradient.DrawingOptions = [.drawsBeforeStartingLocation, .drawsAfterEndingLocation]

		// One palette cycle spans 2W: the top edge shows the first half left -> right, the bottom
		// edge the second half right -> left, so the two meet seamlessly at both ends and the
		// colors run clockwise as the phase grows.
		NSGraphicsContext.saveGraphicsState()
		NSBezierPath(rect: topRect).addClip()
		let topStart = bounds.minX - 2 * w * (1 - phase)
		gradient.draw(from: NSPoint(x: topStart, y: topRect.midY), to: NSPoint(x: topStart + 4 * w, y: topRect.midY), options: options)
		NSGraphicsContext.restoreGraphicsState()

		NSGraphicsContext.saveGraphicsState()
		NSBezierPath(rect: bottomRect).addClip()
		let bottomStart = bounds.minX + 2 * w * (2 - phase)
		gradient.draw(from: NSPoint(x: bottomStart, y: bottomRect.midY), to: NSPoint(x: bottomStart - 4 * w, y: bottomRect.midY), options: options)
		NSGraphicsContext.restoreGraphicsState()

		NSGraphicsContext.restoreGraphicsState()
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

	/// Trigger a smooth flowing marquee (rainbow unless a palette is given) along the outer edges of the currently visible Touch Bar.
	func trigger(duration: TimeInterval = 6.0, palette: MarqueePalette = .rainbow) {
		DispatchQueue.main.async { [weak self] in
			self?.startAnimation(duration: duration, palette: palette)
		}
	}

	func stop() {
		DispatchQueue.main.async { [weak self] in
			self?.tearDown()
		}
	}

	private func startAnimation(duration: TimeInterval, palette: MarqueePalette) {
		tearDown()
		let gradient = palette.makeTwoCycleGradient()

		let targets = activeTouchBarHostViews()
		guard !targets.isEmpty else { return }

		for host in targets {
			let view = RainbowMarqueeEdgeView(frame: host.bounds)
			view.autoresizingMask = [.width, .height]
			view.edgeAlpha = 0.0
			view.gradient = gradient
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
