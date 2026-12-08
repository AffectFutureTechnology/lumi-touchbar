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

internal struct AntigravityContextUsage {
	let callId: String
	let contextTokens: Int        // inputTokens + cacheReadTokens
	let maxContextTokens: Int     // 1_000_000 for Gemini / unlocked, 200_000 for default 3p
	let modelShortName: String    // e.g. "Neon·H", "Opus 5.5"
	let streamingTps: Double?     // e.g. 249.0
	let updatedAtMs: Double?

	var usageFraction: Double {
		guard maxContextTokens > 0 else { return 0 }
		return min(max(Double(contextTokens) / Double(maxContextTokens), 0.0), 1.0)
	}

	var percentInt: Int {
		return Int(round(usageFraction * 100.0))
	}

	var formattedUsed: String {
		return AntigravityFormatters.formatTokens(contextTokens)
	}

	var formattedMax: String {
		return AntigravityFormatters.formatTokens(maxContextTokens)
	}
}

internal struct AntigravityTodaySummary {
	let totalTokens: Int
	let costUSD: Double
	let requestCount: Int

	var formattedTokens: String {
		return AntigravityFormatters.formatTokens(totalTokens)
	}

	var formattedCost: String {
		if costUSD >= 10.0 {
			return String(format: "$%.1f", costUSD)
		}
		return String(format: "$%.2f", costUSD)
	}
}

internal enum AntigravityFormatters {
	static func formatTokens(_ count: Int) -> String {
		if count >= 1_000_000 {
			let m = Double(count) / 1_000_000.0
			return m >= 10.0 ? String(format: "%.0fM", m) : (abs(m - round(m)) < 0.05 ? "\(Int(round(m)))M" : String(format: "%.1fM", m))
		}
		if count >= 1_000 {
			return "\(Int(round(Double(count) / 1_000.0)))K"
		}
		return "\(count)"
	}
}

internal struct AntigravityQuotaSnapshot {
	let planTierName: String?
	let updatedAtMs: Double?
	let syncState: String?
	let pools: [AntigravityQuotaPool]
	let contextUsage: AntigravityContextUsage?
	let todaySummary: AntigravityTodaySummary?

	var isStale: Bool {
		guard let updatedAtMs = updatedAtMs else { return true }
		let ageSec = Date().timeIntervalSince1970 - (updatedAtMs / 1000.0)
		return ageSec > 600 // > 10 minutes
	}
}

/// Lightweight per-consumer handle. All handles share one `AntigravityQuotaMonitor`, so the
/// Antigravity files are watched and parsed once no matter how many consumers are active
/// (completion marquee watcher + quota panel).
internal final class AntigravityQuotaService {

	static let antigravityBundleIdentifiers: Set<String> = [
		"com.google.antigravity",
		"com.google.antigravity-ide"
	]

	static func isAntigravityBundleIdentifier(_ bundleId: String?) -> Bool {
		guard let id = bundleId else { return false }
		return antigravityBundleIdentifiers.contains(id)
	}

	var onUpdate: ((AntigravityQuotaSnapshot?) -> Void)?
	var onGenerationCompleted: (() -> Void)?

	/// Whether this handle wants periodic `onUpdate` calls (for live countdowns) even if nothing changed.
	fileprivate private(set) var wantsTick: Bool = false
	private var isStarted: Bool = false

	deinit {
		if isStarted {
			AntigravityQuotaMonitor.shared.remove(self)
		}
	}

	/// Must be called on the main thread.
	func start(enableTickTimer: Bool = true) {
		wantsTick = enableTickTimer
		if !isStarted {
			isStarted = true
			AntigravityQuotaMonitor.shared.add(self)
		}
		AntigravityQuotaMonitor.shared.deliverLatest(to: self)
	}

	/// Must be called on the main thread.
	func stop() {
		guard isStarted else { return }
		isStarted = false
		AntigravityQuotaMonitor.shared.remove(self)
	}

	func reloadNow() {
		AntigravityQuotaMonitor.shared.reloadNow(force: true)
	}
}

/// Shared, strictly read-only watcher of the Antigravity Context Meter / pricing ledger JSON files.
private final class AntigravityQuotaMonitor {

	static let shared = AntigravityQuotaMonitor()

	private struct FileStamp: Equatable {
		let modified: Date?
		let size: UInt64?
	}

	private struct WeakHandle {
		weak var value: AntigravityQuotaService?
	}

	private let meterDirectoryURL: URL
	private let accountsFileURL: URL
	private let agDirectoryURL: URL
	private let ledgerFileURL: URL

	private let queue = DispatchQueue(label: "io.github.affectfuturetechnology.lumi.AntigravityQuotaMonitor", qos: .utility)

	// Main-thread state
	private var handles: [WeakHandle] = []
	private var pollTimer: Timer?
	private var lastSnapshot: AntigravityQuotaSnapshot?
	private var hasSnapshot: Bool = false
	private var lastTickDelivery: Date = .distantPast

	// Queue state
	private var sources: [DispatchSourceFileSystemObject] = []
	private var debounceWorkItem: DispatchWorkItem?
	private var lastAccountsStamp: FileStamp?
	private var lastLedgerStamp: FileStamp?

	/// Tracks latest observed call so we only trigger completion notifications on genuinely new generations.
	private var lastObservedCallId: String?
	private var lastObservedCallTimestamp: Double = 0
	private var hasCompletedInitialBaseline: Bool = false

	/// Fallback poll: only `stat()`s the two files; JSON is parsed only when they changed.
	private static let pollInterval: TimeInterval = 10
	private static let tickInterval: TimeInterval = 30

	private static let dayFormatter: DateFormatter = {
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.calendar = Calendar(identifier: .gregorian)
		formatter.timeZone = .current
		formatter.dateFormat = "yyyy-MM-dd"
		return formatter
	}()

	private init() {
		let home = FileManager.default.homeDirectoryForCurrentUser
		let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
			?? home.appendingPathComponent("Library/Application Support")
		self.meterDirectoryURL = appSupport.appendingPathComponent("AntigravityContextMeter", isDirectory: true)
		self.accountsFileURL = meterDirectoryURL.appendingPathComponent("accounts_v1.json", isDirectory: false)
		self.agDirectoryURL = home.appendingPathComponent(".gemini/antigravity", isDirectory: true)
		self.ledgerFileURL = agDirectoryURL.appendingPathComponent("pricing_ledger_v1.json", isDirectory: false)
	}

	// MARK: Handles (main thread)

	func add(_ handle: AntigravityQuotaService) {
		handles.removeAll { $0.value == nil || $0.value === handle }
		handles.append(WeakHandle(value: handle))
		if handles.count == 1 {
			startMonitoring()
		}
	}

	func remove(_ handle: AntigravityQuotaService) {
		handles.removeAll { $0.value == nil || $0.value === handle }
		if handles.isEmpty {
			stopMonitoring()
		}
	}

	func deliverLatest(to handle: AntigravityQuotaService) {
		if hasSnapshot {
			handle.onUpdate?(lastSnapshot)
		}
	}

	func reloadNow(force: Bool) {
		queue.async { [weak self] in
			self?.performRead(force: force)
		}
	}

	private func startMonitoring() {
		reloadNow(force: true)
		queue.async { [weak self] in
			self?.rebuildSources()
		}
		pollTimer?.invalidate()
		let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
			self?.pollTick()
		}
		timer.tolerance = 2
		RunLoop.main.add(timer, forMode: .common)
		pollTimer = timer
	}

	private func stopMonitoring() {
		pollTimer?.invalidate()
		pollTimer = nil
		queue.async { [weak self] in
			self?.debounceWorkItem?.cancel()
			self?.debounceWorkItem = nil
			self?.cancelSources()
			// Start fresh next time so a generation that finished while nobody listened doesn't fire.
			self?.hasCompletedInitialBaseline = false
			self?.lastAccountsStamp = nil
			self?.lastLedgerStamp = nil
		}
	}

	private func pollTick() {
		// Cheap stat-based change check; also re-creates watchers if a directory/file appeared or was replaced.
		queue.async { [weak self] in
			guard let self = self else { return }
			if self.sources.count < 4 {
				self.rebuildSources()
			}
			self.performRead(force: false)
		}
		// Periodic refresh for live countdowns, without re-reading the files.
		if Date().timeIntervalSince(lastTickDelivery) >= Self.tickInterval, hasSnapshot {
			lastTickDelivery = Date()
			let snapshot = lastSnapshot
			for handle in handles.compactMap({ $0.value }) where handle.wantsTick {
				handle.onUpdate?(snapshot)
			}
		}
	}

	// MARK: Watchers (queue)

	private func rebuildSources() {
		cancelSources()
		// Directories catch atomic replace (write tmp + rename); files catch in-place writes.
		for url in [meterDirectoryURL, agDirectoryURL, accountsFileURL, ledgerFileURL] {
			if let source = makeWatcher(for: url) {
				sources.append(source)
			}
		}
	}

	private func cancelSources() {
		sources.forEach { $0.cancel() }
		sources.removeAll()
	}

	private func makeWatcher(for url: URL) -> DispatchSourceFileSystemObject? {
		let fd = open(url.path, O_EVTONLY)
		guard fd >= 0 else {
			return nil
		}
		let source = DispatchSource.makeFileSystemObjectSource(
			fileDescriptor: fd,
			eventMask: [.write, .rename, .extend, .attrib, .delete],
			queue: queue
		)
		source.setEventHandler { [weak self, weak source] in
			guard let self = self else { return }
			if let event = source?.data, event.contains(.delete) || event.contains(.rename) {
				// File replaced: our fd points at the old inode, re-open everything.
				self.rebuildSources()
			}
			self.scheduleDebouncedReload()
		}
		source.setCancelHandler {
			close(fd)
		}
		source.resume()
		return source
	}

	private func scheduleDebouncedReload() {
		debounceWorkItem?.cancel()
		let work = DispatchWorkItem { [weak self] in
			self?.performRead(force: false)
		}
		debounceWorkItem = work
		queue.asyncAfter(deadline: .now() + 0.3, execute: work)
	}

	private func stamp(for url: URL) -> FileStamp? {
		guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
			return nil
		}
		return FileStamp(
			modified: attributes[.modificationDate] as? Date,
			size: (attributes[.size] as? NSNumber)?.uint64Value
		)
	}

	private func performRead(force: Bool) {
		let accountsStamp = stamp(for: accountsFileURL)
		let ledgerStamp = stamp(for: ledgerFileURL)
		if !force, accountsStamp == lastAccountsStamp, ledgerStamp == lastLedgerStamp {
			return
		}
		lastAccountsStamp = accountsStamp
		lastLedgerStamp = ledgerStamp

		let snapshot = readSnapshotFromDisk()
		var didCompleteNewTurn = false

		if let usage = snapshot?.contextUsage {
			let ts = usage.updatedAtMs ?? 0
			if !hasCompletedInitialBaseline {
				hasCompletedInitialBaseline = true
				lastObservedCallId = usage.callId
				lastObservedCallTimestamp = ts
			} else if usage.callId != lastObservedCallId && ts >= lastObservedCallTimestamp {
				lastObservedCallId = usage.callId
				lastObservedCallTimestamp = ts
				didCompleteNewTurn = true
			}
		} else if !hasCompletedInitialBaseline {
			hasCompletedInitialBaseline = true
		}

		DispatchQueue.main.async { [weak self] in
			guard let self = self else { return }
			self.lastSnapshot = snapshot
			self.hasSnapshot = true
			self.lastTickDelivery = Date()
			let active = self.handles.compactMap { $0.value }
			active.forEach { $0.onUpdate?(snapshot) }
			if didCompleteNewTurn {
				active.forEach { $0.onGenerationCompleted?() }
			}
		}
	}

	/// Strictly read-only parse of non-sensitive quota, context usage, and today's cost summary.
	private func readSnapshotFromDisk() -> AntigravityQuotaSnapshot? {
		let (contextUsage, todaySummary) = readLedgerMetrics()

		var planTierName: String?
		var syncState: String?
		var updatedAtMs: Double?
		var parsedPools: [AntigravityQuotaPool] = []

		if FileManager.default.fileExists(atPath: accountsFileURL.path),
		   let data = try? Data(contentsOf: accountsFileURL),
		   let root = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
		   let accounts = root["accounts"] as? [String: Any],
		   !accounts.isEmpty {
			let activeKey = root["activeAccountEmail"] as? String
			let accountDict: [String: Any]?
			if let key = activeKey, let matched = accounts[key] as? [String: Any] {
				accountDict = matched
			} else {
				accountDict = accounts.values.compactMap { $0 as? [String: Any] }.first
			}

			if let account = accountDict,
			   let quotaSnapshot = account["quotaSnapshot"] as? [String: Any],
			   let rawPools = quotaSnapshot["pools"] as? [[String: Any]] {
				planTierName = quotaSnapshot["planTierName"] as? String
				syncState = quotaSnapshot["syncState"] as? String
				updatedAtMs = (quotaSnapshot["fetchedAtMs"] as? Double)
					?? (account["lastQuotaUpdatedAtMs"] as? Double)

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
			}
		}

		guard !parsedPools.isEmpty || contextUsage != nil else {
			return nil
		}

		return AntigravityQuotaSnapshot(
			planTierName: planTierName,
			updatedAtMs: updatedAtMs,
			syncState: syncState,
			pools: parsedPools,
			contextUsage: contextUsage,
			todaySummary: todaySummary
		)
	}

	private func readLedgerMetrics() -> (AntigravityContextUsage?, AntigravityTodaySummary?) {
		guard FileManager.default.fileExists(atPath: ledgerFileURL.path),
			  let data = try? Data(contentsOf: ledgerFileURL),
			  let root = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
			  let calls = root["calls"] as? [String: Any],
			  !calls.isEmpty else {
			return (nil, nil)
		}

		let todayString = Self.dayFormatter.string(from: Date())

		var latestCall: [String: Any]?
		var latestTimestamp: Double = -1
		var todayTokens: Int = 0
		var todayCost: Double = 0
		var todayRequests: Int = 0

		for value in calls.values {
			guard let call = value as? [String: Any] else { continue }
			let input = (call["inputTokens"] as? Int) ?? 0
			let cache = (call["cacheReadTokens"] as? Int) ?? (call["cacheTokens"] as? Int) ?? 0
			let output = (call["outputTokens"] as? Int) ?? 0
			let total = (call["totalTokens"] as? Int) ?? (input + cache + output)

			if (call["date"] as? String) == todayString {
				todayTokens += total
				todayCost += (call["costUSD"] as? Double) ?? 0
				todayRequests += 1
			}

			guard input + cache > 0 else { continue }
			let ts = (call["updatedAt"] as? Double)
				?? (call["liveObservedAtMs"] as? Double)
				?? (call["timestamp"] as? Double)
				?? 0
			if ts > latestTimestamp {
				latestTimestamp = ts
				latestCall = call
			}
		}

		let summary: AntigravityTodaySummary? = todayRequests > 0
			? AntigravityTodaySummary(totalTokens: todayTokens, costUSD: todayCost, requestCount: todayRequests)
			: nil

		guard let call = latestCall else { return (nil, summary) }
		let callId = (call["callId"] as? String) ?? "\(latestTimestamp)"
		let input = (call["inputTokens"] as? Int) ?? 0
		let cache = (call["cacheReadTokens"] as? Int) ?? (call["cacheTokens"] as? Int) ?? 0
		let ctxTokens = input + cache
		let modelKey = ((call["modelKey"] as? String) ?? "").lowercased()
		let modelRaw = (call["model"] as? String) ?? (call["modelLabel"] as? String) ?? modelKey
		let maxCtx: Int
		if modelKey.contains("gemini") || ctxTokens > 200_000 {
			maxCtx = 1_000_000
		} else {
			maxCtx = 200_000
		}

		let streamingTps = (call["streamingTps"] as? Double) ?? (call["tps"] as? Double)
		let usage = AntigravityContextUsage(
			callId: callId,
			contextTokens: ctxTokens,
			maxContextTokens: maxCtx,
			modelShortName: Self.compactModelName(modelRaw),
			streamingTps: streamingTps,
			updatedAtMs: latestTimestamp > 0 ? latestTimestamp : nil
		)
		return (usage, summary)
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

	private static func compactModelName(_ raw: String) -> String {
		var s = raw
		s = s.replacingOccurrences(of: "Gemini 4 ", with: "")
		s = s.replacingOccurrences(of: "Gemini ", with: "G")
		s = s.replacingOccurrences(of: "Claude ", with: "")
		s = s.replacingOccurrences(of: " (High)", with: "·H")
		s = s.replacingOccurrences(of: " (Medium)", with: "·M")
		s = s.replacingOccurrences(of: " (Low)", with: "·L")
		s = s.replacingOccurrences(of: " (XHigh)", with: "·XH")
		return s.trimmingCharacters(in: .whitespacesAndNewlines)
	}
}
