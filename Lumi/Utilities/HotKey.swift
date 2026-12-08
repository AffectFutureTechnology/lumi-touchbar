//
//  HotKey.swift
//  Pock
//
//  Created by Pierluigi Galdi on 10/03/21.
//

import Foundation

public class HotKey {

	/// Target & Selector
	private var target: AnyObject?
	private var selector: Selector?

	/// Hit-count
	private var hitCount: Int = 0
	private var hitTimer: Timer?
	private var globalMonitor: Any?
	private var localMonitor: Any?
	private var globalKeyDownMonitor: Any?
	private var localKeyDownMonitor: Any?

	/// Initialiser
	public init(key: NSEvent.ModifierFlags, double: Bool = false, target: AnyObject, selector: Selector) {
		self.target = target
		self.selector = selector
		let handler: (NSEvent) -> Void = { [weak self] event in
			let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
			guard flags == key else {
				// Another modifier was pressed together with key; cancel pending double-tap.
				if !flags.isEmpty {
					self?.hitCount = 0
					self?.hitTimer?.invalidate()
					self?.hitTimer = nil
				}
				return
			}
			if double {
				self?.hitCount += 1
				self?.hitTimer?.invalidate()
				if self?.hitCount == 2 {
					self?.hitCount = 0
					self?.hitTimer = nil
					DispatchQueue.main.async {
						_ = self?.target?.perform(self?.selector)
					}
				} else {
					self?.hitTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false, block: { [weak self] _ in
						self?.hitCount = 0
						self?.hitTimer = nil
					})
				}
			} else {
				DispatchQueue.main.async {
					_ = self?.target?.perform(self?.selector)
				}
			}
		}
		globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handler)
		localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
			handler(event)
			return event
		}
		if double {
			// A regular key pressed between the two taps (e.g. ctrl+C, then ctrl) is not a double-tap.
			// Only resets the counter; key contents are never read.
			let resetHandler: (NSEvent) -> Void = { [weak self] _ in
				guard let self = self, self.hitCount > 0 else { return }
				self.hitCount = 0
				self.hitTimer?.invalidate()
				self.hitTimer = nil
			}
			globalKeyDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: resetHandler)
			localKeyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
				resetHandler(event)
				return event
			}
		}
	}

	deinit {
		if let monitor = globalMonitor {
			NSEvent.removeMonitor(monitor)
		}
		if let monitor = localMonitor {
			NSEvent.removeMonitor(monitor)
		}
		if let monitor = globalKeyDownMonitor {
			NSEvent.removeMonitor(monitor)
		}
		if let monitor = localKeyDownMonitor {
			NSEvent.removeMonitor(monitor)
		}
	}

}
