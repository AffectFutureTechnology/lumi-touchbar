//
//  RainbowMarqueeEdgeOverlay.swift
//  Pock
//

import Cocoa

/// Transparent pass-through view that renders a smooth, glowing rainbow marquee along the Touch Bar perimeter.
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
		guard edgeAlpha > 0.01, bounds.width > 16, bounds.height > 8 else { return }

		let insetRect = bounds.insetBy(dx: 1.5, dy: 1.5)
		let w = insetRect.width
		let h = insetRect.height
		let perimeter = 2.0 * (w + h)
		guard perimeter > 0 else { return }

		let segments = 84
		let segLen = perimeter / CGFloat(segments)

		func pointOnPerimeter(_ dRaw: CGFloat) -> NSPoint {
			var d = dRaw.truncatingRemainder(dividingBy: perimeter)
			if d < 0 { d += perimeter }
			if d <= w {
				return NSPoint(x: insetRect.minX + d, y: insetRect.minY)
			}
			d -= w
			if d <= h {
				return NSPoint(x: insetRect.maxX, y: insetRect.minY + d)
			}
			d -= h
			if d <= w {
				return NSPoint(x: insetRect.maxX - d, y: insetRect.maxY)
			}
			d -= w
			return NSPoint(x: insetRect.minX, y: insetRect.maxY - d)
		}

		// Two-pass neon rainbow stroke: soft outer glow + crisp inner core.
		for pass in 0..<2 {
			let lineWidth: CGFloat = pass == 0 ? 4.2 : 2.0
			let passAlpha: CGFloat = (pass == 0 ? 0.30 : 0.98) * edgeAlpha

			for i in 0..<segments {
				let d0 = CGFloat(i) * segLen
				let d1 = CGFloat(i + 1) * segLen + 0.8 // tiny overlap prevents hairline seams
				let p0 = pointOnPerimeter(d0)
				let p1 = pointOnPerimeter(d1)

				var hue = (CGFloat(i) / CGFloat(segments) - phase).truncatingRemainder(dividingBy: 1.0)
				if hue < 0 { hue += 1.0 }

				let color = NSColor(calibratedHue: hue, saturation: 0.96, brightness: 1.0, alpha: passAlpha)
				color.setStroke()

				let path = NSBezierPath()
				path.lineWidth = lineWidth
				path.lineCapStyle = .round
				path.move(to: p0)
				path.line(to: p1)
				path.stroke()
			}
		}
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

		let phase = CGFloat((elapsed * 0.78).truncatingRemainder(dividingBy: 1.0))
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
		// Prefer the topmost function row view if multiple exist
		if let last = result.last {
			return [last]
		}
		return result
	}
}
