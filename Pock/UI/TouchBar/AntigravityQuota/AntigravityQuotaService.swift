//
//  AntigravityQuotaService.swift
//  Pock
//

import Foundation

internal struct AntigravityQuotaBucket {
	let bucketId: String
	let windowShort: String       // e.g. "5h", "7d"
	let windowLabel: String       // e.g. "5小时限额", "每周限额"
	let remainingFraction: Double // 0.0 ... 1.0
	let percentText: String       // e.g. "86%"
	let isExhausted: Bool
	let resetAtMs: Double?
	let resetTimeText: String?    // e.g. "12-08 14:20"
	let fallbackCountdown: String?
	let paceTierKey: String?      // e.g. "surplus", "on_track", "overburn", "critical"

	/// Compact live countdown string such as "3h08m", "4d13h", "42m".
	var liveCountdownShort: String? {
		guard let resetAtMs = resetAtMs else {
			return nil
		}
		let remainingSec = Int((resetAtMs / 1000.0) - Date().timeIntervalSince1970)
		if remainingSec <= 0 {
			return "0m"
		}
		let totalMin = remainingSec / 60
		let days = totalMin / (60 * 24)
		let hours = (totalMin % (60 * 24)) / 60
		let mins = totalMin % 60
		if days > 0 {
			return "\(days)d\(hours)h"
		} else if hours > 0 {
			return String(format: "%dh%02dm", hours, mins)
		} else {
			return "\(max(1, mins))m"
		}
	}
}

internal struct AntigravityQuotaPool {
	let poolKey: String
	let shortTitle: String // "Gemini" or "Claude/GPT"
	let buckets: [AntigravityQuotaBucket]

	var fiveHourBucket: AntigravityQuotaBucket? {
		return buckets.first(where: { $0.windowShort.lowercased() == "5h" })
	}

	var weeklyBucket: AntigravityQuotaBucket? {
		return buckets.first(where: { $0.windowShort.lowercased() == "7d" })
	}
}

internal struct AntigravityQuotaSnapshot {
	let planTierName: String?
	let updatedAtMs: Double?
	let syncState: String?
	let pools: [AntigravityQuotaPool]

	var isStale: Bool {
		guard let updatedAtMs = updatedAtMs else { return true }
		let ageSec = Date().timeIntervalSince1970 - (updatedAtMs / 1000.0)
		return ageSec > 600 // > 10 minutes
	}
}

internal final class AntigravityQuotaService {

	static let antigravityBundleIdentifier = "com.google.antigravity"

	private let directoryURL: URL
	private let accountsFileURL: URL
	private var directoryFD: CInt = -1
	private var dispatchSource: DispatchSourceFileSystemObject?
	private var debounceWorkItem: DispatchWorkItem?
	private var tickTimer: Timer?
	private let queue = DispatchQueue(label: "com.pigigaldi.pock.AntigravityQuotaService", qos: .utility)

	var onUpdate: ((AntigravityQuotaSnapshot?) -> Void)?

	init() {
		let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
			?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
		self.directoryURL = appSupport.appendingPathComponent("AntigravityContextMeter", isDirectory: true)
		self.accountsFileURL = directoryURL.appendingPathComponent("accounts_v1.json", isDirectory: false)
	}

	deinit {
		stop()
	}

	func start() {
		reloadNow()
		startDirectoryWatcher()
		startTickTimer()
	}

	func stop() {
		debounceWorkItem?.cancel()
		debounceWorkItem = nil
		tickTimer?.invalidate()
		tickTimer = nil
		stopDirectoryWatcher()
	}

	func reloadNow() {
		queue.async { [weak self] in
			guard let self = self else { return }
			let snapshot = self.readSnapshotFromDisk()
			DispatchQueue.main.async { [weak self] in
				self?.onUpdate?(snapshot)
			}
		}
	}

	private func startTickTimer() {
		DispatchQueue.main.async { [weak self] in
			self?.tickTimer?.invalidate()
			self?.tickTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
				self?.reloadNow()
			}
		}
	}

	private func startDirectoryWatcher() {
		stopDirectoryWatcher()
		let fd = open(directoryURL.path, O_EVTONLY)
		guard fd >= 0 else {
			return
		}
		directoryFD = fd
		let source = DispatchSource.makeFileSystemObjectSource(
			fileDescriptor: fd,
			eventMask: [.write, .rename, .extend, .attrib],
			queue: queue
		)
		source.setEventHandler { [weak self] in
			self?.scheduleDebouncedReload()
		}
		source.setCancelHandler { [weak self] in
			if let fd = self?.directoryFD, fd >= 0 {
				close(fd)
				self?.directoryFD = -1
			}
		}
		dispatchSource = source
		source.resume()
	}

	private func stopDirectoryWatcher() {
		dispatchSource?.cancel()
		dispatchSource = nil
	}

	private func scheduleDebouncedReload() {
		debounceWorkItem?.cancel()
		let work = DispatchWorkItem { [weak self] in
			guard let self = self else { return }
			let snapshot = self.readSnapshotFromDisk()
			DispatchQueue.main.async { [weak self] in
				self?.onUpdate?(snapshot)
			}
		}
		debounceWorkItem = work
		queue.asyncAfter(deadline: .now() + 0.3, execute: work)
	}

	/// Strictly read-only parse of non-sensitive quota fields from AntigravityContextMeter's local JSON.
	private func readSnapshotFromDisk() -> AntigravityQuotaSnapshot? {
		guard FileManager.default.fileExists(atPath: accountsFileURL.path),
			  let data = try? Data(contentsOf: accountsFileURL),
			  let root = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
			  let accounts = root["accounts"] as? [String: Any],
			  !accounts.isEmpty else {
			return nil
		}

		let activeKey = root["activeAccountEmail"] as? String
		let accountDict: [String: Any]?
		if let key = activeKey, let matched = accounts[key] as? [String: Any] {
			accountDict = matched
		} else {
			accountDict = accounts.values.compactMap { $0 as? [String: Any] }.first
		}

		guard let account = accountDict,
			  let quotaSnapshot = account["quotaSnapshot"] as? [String: Any],
			  let rawPools = quotaSnapshot["pools"] as? [[String: Any]] else {
			return nil
		}

		let planTierName = quotaSnapshot["planTierName"] as? String
		let syncState = quotaSnapshot["syncState"] as? String
		let updatedAtMs = (quotaSnapshot["fetchedAtMs"] as? Double)
			?? (account["lastQuotaUpdatedAtMs"] as? Double)

		var parsedPools: [AntigravityQuotaPool] = []
		for rawPool in rawPools {
			let poolKey = (rawPool["poolKey"] as? String) ?? ""
			let rawTitle = (rawPool["title"] as? String) ?? poolKey
			let shortTitle = Self.compactPoolTitle(poolKey: poolKey, rawTitle: rawTitle)
			let rawBuckets = (rawPool["buckets"] as? [[String: Any]]) ?? []

			var buckets: [AntigravityQuotaBucket] = []
			for rawBucket in rawBuckets {
				let bucketId = (rawBucket["bucketId"] as? String) ?? ""
				let windowShort = (rawBucket["windowShort"] as? String) ?? ""
				let windowLabel = (rawBucket["windowLabel"] as? String) ?? windowShort
				let fraction = (rawBucket["remainingFraction"] as? Double) ?? 0.0
				let clamped = min(max(fraction, 0.0), 1.0)
				let percentText = (rawBucket["percentText"] as? String) ?? "\(Int(round(clamped * 100)))%"
				let isExhausted = (rawBucket["isExhausted"] as? Bool) ?? (clamped <= 0.001)
				let resetAtMs = rawBucket["resetAtMs"] as? Double
				let resetTimeText = rawBucket["resetTimeText"] as? String
				let countdownText = rawBucket["countdownText"] as? String
				let paceTier = (rawBucket["pace"] as? [String: Any])?["tierKey"] as? String

				buckets.append(AntigravityQuotaBucket(
					bucketId: bucketId,
					windowShort: windowShort,
					windowLabel: windowLabel,
					remainingFraction: clamped,
					percentText: percentText,
					isExhausted: isExhausted,
					resetAtMs: resetAtMs,
					resetTimeText: resetTimeText,
					fallbackCountdown: countdownText,
					paceTierKey: paceTier
				))
			}

			// Sort 5h before 7d for consistent display
			buckets.sort { lhs, rhs in
				let lOrder = lhs.windowShort.lowercased() == "5h" ? 0 : 1
				let rOrder = rhs.windowShort.lowercased() == "5h" ? 0 : 1
				return lOrder < rOrder
			}

			if !buckets.isEmpty {
				parsedPools.append(AntigravityQuotaPool(
					poolKey: poolKey,
					shortTitle: shortTitle,
					buckets: buckets
				))
			}
		}

		guard !parsedPools.isEmpty else {
			return nil
		}

		return AntigravityQuotaSnapshot(
			planTierName: planTierName,
			updatedAtMs: updatedAtMs,
			syncState: syncState,
			pools: parsedPools
		)
	}

	private static func compactPoolTitle(poolKey: String, rawTitle: String) -> String {
		let lowerKey = poolKey.lowercased()
		let lowerTitle = rawTitle.lowercased()
		if lowerKey.contains("gemini") || lowerTitle.contains("gemini") {
			return "Gemini"
		}
		if lowerKey.contains("3p") || lowerTitle.contains("claude") || lowerTitle.contains("gpt") {
			return "Claude/GPT"
		}
		return rawTitle
	}
}
