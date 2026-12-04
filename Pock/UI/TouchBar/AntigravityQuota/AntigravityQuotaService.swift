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

internal final class AntigravityQuotaService {

	static let antigravityBundleIdentifiers: Set<String> = [
		"com.google.antigravity",
		"com.google.antigravity-ide"
	]

	static func isAntigravityBundleIdentifier(_ bundleId: String?) -> Bool {
		guard let id = bundleId else { return false }
		return antigravityBundleIdentifiers.contains(id)
	}

	private let meterDirectoryURL: URL
	private let accountsFileURL: URL
	private let agDirectoryURL: URL
	private let ledgerFileURL: URL

	private var meterDispatchSource: DispatchSourceFileSystemObject?
	private var agDispatchSource: DispatchSourceFileSystemObject?
	private var debounceWorkItem: DispatchWorkItem?
	private var tickTimer: Timer?
	private let queue = DispatchQueue(label: "com.pigigaldi.pock.AntigravityQuotaService", qos: .utility)

	/// Tracks latest observed call so we only trigger completion notifications on genuinely new generations.
	private var lastObservedCallId: String?
	private var lastObservedCallTimestamp: Double = 0
	private var hasCompletedInitialBaseline: Bool = false

	var onUpdate: ((AntigravityQuotaSnapshot?) -> Void)?
	var onGenerationCompleted: (() -> Void)?

	init() {
		let home = FileManager.default.homeDirectoryForCurrentUser
		let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
			?? home.appendingPathComponent("Library/Application Support")
		self.meterDirectoryURL = appSupport.appendingPathComponent("AntigravityContextMeter", isDirectory: true)
		self.accountsFileURL = meterDirectoryURL.appendingPathComponent("accounts_v1.json", isDirectory: false)
		self.agDirectoryURL = home.appendingPathComponent(".gemini/antigravity", isDirectory: true)
		self.ledgerFileURL = agDirectoryURL.appendingPathComponent("pricing_ledger_v1.json", isDirectory: false)
	}

	deinit {
		stop()
	}

	func start(enableTickTimer: Bool = true) {
		reloadNow()
		startDirectoryWatchers()
		if enableTickTimer {
			startTickTimer()
		}
	}

	func stop() {
		debounceWorkItem?.cancel()
		debounceWorkItem = nil
		tickTimer?.invalidate()
		tickTimer = nil
		stopDirectoryWatchers()
	}

	func reloadNow() {
		queue.async { [weak self] in
			self?.performReadAndDispatch()
		}
	}

	private func performReadAndDispatch() {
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
			self?.onUpdate?(snapshot)
			if didCompleteNewTurn {
				self?.onGenerationCompleted?()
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

	private func startDirectoryWatchers() {
		stopDirectoryWatchers()
		meterDispatchSource = makeWatcher(for: meterDirectoryURL)
		agDispatchSource = makeWatcher(for: agDirectoryURL)
	}

	private func makeWatcher(for dirURL: URL) -> DispatchSourceFileSystemObject? {
		let fd = open(dirURL.path, O_EVTONLY)
		guard fd >= 0 else {
			return nil
		}
		let source = DispatchSource.makeFileSystemObjectSource(
			fileDescriptor: fd,
			eventMask: [.write, .rename, .extend, .attrib],
			queue: queue
		)
		source.setEventHandler { [weak self] in
			self?.scheduleDebouncedReload()
		}
		source.setCancelHandler {
			close(fd)
		}
		source.resume()
		return source
	}

	private func stopDirectoryWatchers() {
		meterDispatchSource?.cancel()
		meterDispatchSource = nil
		agDispatchSource?.cancel()
		agDispatchSource = nil
	}

	private func scheduleDebouncedReload() {
		debounceWorkItem?.cancel()
		let work = DispatchWorkItem { [weak self] in
			self?.performReadAndDispatch()
		}
		debounceWorkItem = work
		queue.asyncAfter(deadline: .now() + 0.3, execute: work)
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

		let formatter = DateFormatter()
		formatter.dateFormat = "yyyy-MM-dd"
		let todayString = formatter.string(from: Date())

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
