import Foundation
import OSLog

// MARK: - Benchmark Definitions

enum Benchmark: String, CaseIterable, Identifiable {
    // Broad Market
    case sp500       = "^GSPC"
    case totalMarket = "VTI"
    case nasdaq100   = "^IXIC"

    // Stable / Bond
    case totalBond   = "BND"
    case spBond      = "SPAB"

    // Growth / High Reward
    case arkInnovation = "ARKK"
    case nasdaqETF     = "QQQ"
    case russell2000   = "^RUT"

    // International
    case intlDeveloped = "VXUS"
    case emergingMkts  = "VWO"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sp500:         return "S&P 500"
        case .totalMarket:   return "Total Market (VTI)"
        case .nasdaq100:     return "NASDAQ"
        case .totalBond:     return "Total Bond (BND)"
        case .spBond:        return "Agg Bond (SPAB)"
        case .arkInnovation: return "ARK Innovation"
        case .nasdaqETF:     return "NASDAQ 100 (QQQ)"
        case .russell2000:   return "Russell 2000"
        case .intlDeveloped: return "Int'l Developed (VXUS)"
        case .emergingMkts:  return "Emerging Mkts (VWO)"
        }
    }

    var category: BenchmarkCategory {
        switch self {
        case .sp500, .totalMarket, .nasdaq100:
            return .broadMarket
        case .totalBond, .spBond:
            return .stableBonds
        case .arkInnovation, .nasdaqETF, .russell2000:
            return .growthHighReward
        case .intlDeveloped, .emergingMkts:
            return .international
        }
    }

    /// URL-encoded symbol for Yahoo Finance
    var urlEncoded: String {
        rawValue.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? rawValue
    }

    /// Whether this benchmark is available for free users
    var isFree: Bool {
        self == .sp500
    }
}

enum BenchmarkCategory: String, CaseIterable {
    case broadMarket     = "Broad Market"
    case stableBonds     = "Stable / Bonds"
    case growthHighReward = "Growth / High Reward"
    case international   = "International"

    var benchmarks: [Benchmark] {
        Benchmark.allCases.filter { $0.category == self }
    }
}

// MARK: - Benchmark Service

/// Fetches historical close prices from Yahoo Finance's public chart API for any benchmark.
actor BenchmarkService {
    static let shared = BenchmarkService()

    /// Cache keyed by "SYMBOL-range"
    private var cache: [String: [(date: Date, close: Double)]] = [:]
    private let logger = Logger(subsystem: "com.vishal.NetWorthTracker", category: "benchmark")
    private let persistentCacheLifetime: TimeInterval = 12 * 60 * 60

    private var cacheDirectoryURL: URL? {
        let fileManager = FileManager.default
        guard let cachesDirectory = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }

        let directory = cachesDirectory.appendingPathComponent("BenchmarkCache", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    private func yahooRange(from startDate: Date?) -> String {
        guard let start = startDate else { return "max" }
        let days = Calendar.current.dateComponents([.day], from: start, to: Date()).day ?? 0
        switch days {
        case ..<100: return "6mo"
        case ..<200: return "1y"
        case ..<400: return "2y"
        case ..<800: return "5y"
        default: return "max"
        }
    }

    private func persistentCacheURL(for cacheKey: String) -> URL? {
        guard let cacheDirectoryURL else { return nil }
        let fileName = cacheKey
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "^", with: "_")
        return cacheDirectoryURL.appendingPathComponent(fileName).appendingPathExtension("json")
    }

    private func loadPersistentCache(for cacheKey: String, allowingStaleData: Bool) -> [(date: Date, close: Double)]? {
        guard
            let fileURL = persistentCacheURL(for: cacheKey),
            let data = try? Data(contentsOf: fileURL),
            let rawObject = try? JSONSerialization.jsonObject(with: data),
            let root = rawObject as? [String: Any],
            let savedAtInterval = root["savedAt"] as? TimeInterval,
            let rawPoints = root["points"] as? [[String: Any]]
        else {
            return nil
        }

        if !allowingStaleData,
           Date().timeIntervalSince(Date(timeIntervalSince1970: savedAtInterval)) > persistentCacheLifetime {
            return nil
        }

        let points = rawPoints.compactMap { point -> (date: Date, close: Double)? in
            guard
                let timestamp = point["timestamp"] as? TimeInterval,
                let close = point["close"] as? Double
            else {
                return nil
            }

            return (date: Date(timeIntervalSince1970: timestamp), close: close)
        }

        return points.isEmpty ? nil : points
    }

    private func savePersistentCache(_ history: [(date: Date, close: Double)], for cacheKey: String) {
        guard let fileURL = persistentCacheURL(for: cacheKey) else { return }
        let payload: [String: Any] = [
            "savedAt": Date().timeIntervalSince1970,
            "points": history.map { point in
                [
                    "timestamp": point.date.timeIntervalSince1970,
                    "close": point.close
                ]
            }
        ]

        do {
            let data = try JSONSerialization.data(withJSONObject: payload)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            logger.error("Failed to persist benchmark cache: \(error.localizedDescription)")
        }
    }

    func fetchHistory(for benchmark: Benchmark, from startDate: Date? = nil) async throws -> [(date: Date, close: Double)] {
        let range = yahooRange(from: startDate)
        let cacheKey = "\(benchmark.rawValue)-\(range)"

        if let cached = cache[cacheKey] {
            return cached
        }

        if let persistedCache = loadPersistentCache(for: cacheKey, allowingStaleData: false) {
            cache[cacheKey] = persistedCache
            return persistedCache
        }

        let encodedSymbol = benchmark.rawValue.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? benchmark.rawValue
        let urlString = "https://query1.finance.yahoo.com/v8/finance/chart/\(encodedSymbol)?range=\(range)&interval=1d"

        guard let url = URL(string: urlString) else {
            throw BenchmarkError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                throw BenchmarkError.networkError
            }

            let rawObject = try JSONSerialization.jsonObject(with: data)
            guard
                let root = rawObject as? [String: Any],
                let chart = root["chart"] as? [String: Any],
                let results = chart["result"] as? [[String: Any]],
                let result = results.first,
                let timestamps = result["timestamp"] as? [TimeInterval],
                let indicators = result["indicators"] as? [String: Any],
                let quotes = indicators["quote"] as? [[String: Any]],
                let quote = quotes.first,
                let closes = quote["close"] as? [Double?]
            else {
                throw BenchmarkError.noData
            }

            var history: [(date: Date, close: Double)] = []
            for (i, ts) in timestamps.enumerated() {
                if let close = closes[i] {
                    let date = Date(timeIntervalSince1970: TimeInterval(ts))
                    let day = Calendar.current.startOfDay(for: date)
                    history.append((date: day, close: close))
                }
            }

            guard !history.isEmpty else {
                throw BenchmarkError.noData
            }

            cache[cacheKey] = history
            savePersistentCache(history, for: cacheKey)
            return history
        } catch {
            if let staleCache = loadPersistentCache(for: cacheKey, allowingStaleData: true) {
                logger.error("Benchmark refresh failed. Using stale cached data instead: \(error.localizedDescription)")
                cache[cacheKey] = staleCache
                return staleCache
            }

            if let benchmarkError = error as? BenchmarkError {
                throw benchmarkError
            }
            throw BenchmarkError.networkError
        }
    }

    /// Normalize data to percentage change from the start of the given date range.
    func normalizedPercentChange(for benchmark: Benchmark, from startDate: Date, to endDate: Date) async throws -> [(date: Date, percentChange: Double)] {
        let history = try await fetchHistory(for: benchmark, from: startDate)

        let filtered = history.filter { $0.date >= Calendar.current.startOfDay(for: startDate) &&
                                         $0.date <= Calendar.current.startOfDay(for: endDate) }

        guard let baseClose = filtered.first?.close, baseClose != 0 else {
            return []
        }

        return filtered.map { entry in
            (date: entry.date, percentChange: (entry.close - baseClose) / baseClose)
        }
    }

    /// Given a starting investment amount, return what that amount would be worth
    /// at each date if invested in this benchmark at the start date.
    /// e.g. startingAmount = 10000, benchmark grew 5% → returns 10500
    func growthValues(for benchmark: Benchmark, startingAmount: Double, from startDate: Date, to endDate: Date) async throws -> [(date: Date, value: Double)] {
        let history = try await fetchHistory(for: benchmark, from: startDate)

        let filtered = history.filter { $0.date >= Calendar.current.startOfDay(for: startDate) &&
                                         $0.date <= Calendar.current.startOfDay(for: endDate) }

        guard let baseClose = filtered.first?.close, baseClose != 0 else {
            return []
        }

        return filtered.map { entry in
            let growthFactor = entry.close / baseClose
            return (date: entry.date, value: startingAmount * growthFactor)
        }
    }

    /// Compute what a dollar-cost-averaged investment would be worth at each date.
    /// Models: "What if I invested `initialAmount` on `startDate`, then contributed
    /// each `(date, amount)` entry on its date at the prevailing price?"
    /// Returns the portfolio value (number of shares × close price) at each date.
    ///
    /// Use case: compare home equity (down payment + monthly mortgage payments) to
    /// the same cash flow invested in S&P 500 over time.
    func growthValuesWithContributions(
        for benchmark: Benchmark,
        initialAmount: Double,
        contributions: [(date: Date, amount: Double)],
        from startDate: Date,
        to endDate: Date
    ) async throws -> [(date: Date, value: Double)] {
        let history = try await fetchHistory(for: benchmark, from: startDate)

        let calendar = Calendar.current
        let filtered = history.filter { $0.date >= calendar.startOfDay(for: startDate) &&
                                         $0.date <= calendar.startOfDay(for: endDate) }

        guard let baseClose = filtered.first?.close, baseClose != 0 else {
            return []
        }

        // Normalize contribution dates to start-of-day & sort.
        // Allow negative amounts (rent-vs-buy mode): a negative contribution
        // represents "selling" shares to cover the gap when home cost < rent.
        let sortedContribs = contributions
            .filter { $0.amount != 0 }
            .map { (date: calendar.startOfDay(for: $0.date), amount: $0.amount) }
            .sorted { $0.date < $1.date }

        /// Find the closing price on or before a given date (nearest trading day)
        func priceOnOrBefore(_ date: Date) -> Double? {
            let day = calendar.startOfDay(for: date)
            // Walk backwards to find the latest close at or before `day`
            var lastClose: Double? = nil
            for entry in filtered {
                if entry.date <= day { lastClose = entry.close }
                else { break }
            }
            return lastClose
        }

        // Start: buy initial shares at base close
        var shares = baseClose > 0 ? (initialAmount / baseClose) : 0
        var contribIdx = 0

        var results: [(date: Date, value: Double)] = []
        for entry in filtered {
            // Apply any contributions whose date is ≤ this trading day
            while contribIdx < sortedContribs.count,
                  sortedContribs[contribIdx].date <= entry.date {
                let contrib = sortedContribs[contribIdx]
                // Use the close on the contribution date (or nearest prior trading day)
                let price = priceOnOrBefore(contrib.date) ?? entry.close
                if price > 0 {
                    shares += contrib.amount / price
                }
                contribIdx += 1
            }
            results.append((date: entry.date, value: shares * entry.close))
        }

        return results
    }
}

// Keep backward compatibility alias
typealias SP500Service = BenchmarkService

enum BenchmarkError: LocalizedError {
    case invalidURL
    case networkError
    case noData

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid Yahoo Finance URL"
        case .networkError: return "Failed to fetch benchmark data"
        case .noData: return "No benchmark data available"
        }
    }
}
