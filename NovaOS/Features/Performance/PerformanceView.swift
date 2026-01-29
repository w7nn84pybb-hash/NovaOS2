import SwiftUI
import SwiftData
import Charts

struct PerformanceView: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState

    @Query(sort: \NovaAccount.createdAt, order: .reverse) private var accounts: [NovaAccount]
    @Query(sort: \NovaTrade.date, order: .reverse) private var trades: [NovaTrade]

    enum PerfRange: String, CaseIterable {
        case w1 = "1W"
        case m1 = "1M"
        case m3 = "3M"
        case ytd = "YTD"
        case y1 = "1Y"
        case all = "ALL"
    }

    enum HorizonFilter: String, CaseIterable {
        case all = "All"
        case zeroDTE = "0DTE"
        case daily = "Daily"
        case weekly = "Weekly"
    }

    enum TimeBucket: String, CaseIterable, Identifiable {
        case morning = "Morning"
        case noon = "Noon"
        case postNoon = "Post-noon"
        case other = "Other"
        var id: String { rawValue }
    }

    @State private var range: PerfRange = .m1
    @State private var horizon: HorizonFilter = .all

    private var activeAccountId: UUID {
        let active = NovaLogic.activeAccount(accounts: accounts.filter { !$0.isArchived }, activeId: state.activeAccountID)
        return active?.id ?? accounts.first?.id ?? UUID()
    }

    private var earliestDate: Date {
        let accountCreated = accounts.filter { !$0.isArchived }.map(\.createdAt).min() ?? Date()
        let tradeDate = trades.filter { $0.accountId == activeAccountId }.map(\.date).min() ?? Date()
        return min(accountCreated, tradeDate)
    }

    private func rangeStart(now: Date) -> Date {
        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: now)

        switch range {
        case .w1:
            return cal.date(byAdding: .day, value: -6, to: startOfDay) ?? startOfDay
        case .m1:
            return cal.date(byAdding: .day, value: -29, to: startOfDay) ?? startOfDay
        case .m3:
            return cal.date(byAdding: .day, value: -89, to: startOfDay) ?? startOfDay
        case .ytd:
            let comps = cal.dateComponents([.year], from: now)
            return cal.date(from: comps) ?? startOfDay
        case .y1:
            return cal.date(byAdding: .day, value: -364, to: startOfDay) ?? startOfDay
        case .all:
            return cal.startOfDay(for: earliestDate)
        }
    }

    private func classifyHorizon(_ t: NovaTrade) -> HorizonFilter {
        let s = "\(t.type) \(t.strategy) \(t.notes)".lowercased()

        if s.contains("0dte") || s.contains("0 dte") || s.contains("0-dte") || s.contains("same day") || s.contains("same-day") {
            return .zeroDTE
        }
        if s.contains("weekly") || s.contains("week") || s.contains("1w") || s.contains("wk") {
            return .weekly
        }
        if s.contains("daily") || s.contains("day") || s.contains("1d") {
            return .daily
        }
        // Default bucket when unspecified
        return .daily
    }

    private func timeBucket(for date: Date) -> TimeBucket {
        let hour = Calendar.current.component(.hour, from: date)
        // Simple, predictable buckets (user-requested): morning / noon / post-noon
        if hour < 12 { return .morning }
        if hour < 14 { return .noon }
        if hour < 19 { return .postNoon }
        return .other
    }

    private var scopedTrades: [NovaTrade] {
        let start = rangeStart(now: Date())
        return trades.filter { t in
            t.accountId == activeAccountId && t.date >= start
        }
    }

    private var filteredTrades: [NovaTrade] {
        guard horizon != .all else { return scopedTrades }
        return scopedTrades.filter { classifyHorizon($0) == horizon }
    }

    fileprivate struct TradeStats {
        var count: Int
        var net: Double
        var wins: Int
        var losses: Int
        var winRate: Double
        var grossProfit: Double
        var grossLossAbs: Double
        var profitFactor: Double
        var avgWin: Double
        var avgLossAbs: Double
        var avgWinLossRatio: Double
        var biggestWin: NovaTrade?
        var biggestLoss: NovaTrade?
    }

    private func stats(for list: [NovaTrade]) -> TradeStats {
        let count = list.count
        let net = list.reduce(0) { $0 + $1.pnl }

        let wins = list.filter { $0.pnl > 0 }
        let losses = list.filter { $0.pnl < 0 }

        let grossProfit = wins.reduce(0) { $0 + $1.pnl }
        let grossLossAbs = abs(losses.reduce(0) { $0 + $1.pnl })

        let avgWin = wins.isEmpty ? 0 : grossProfit / Double(wins.count)
        let avgLossAbs = losses.isEmpty ? 0 : abs(losses.reduce(0) { $0 + $1.pnl }) / Double(losses.count)

        let profitFactor = grossLossAbs == 0 ? (grossProfit > 0 ? Double.infinity : 0) : grossProfit / grossLossAbs
        let winRate = count == 0 ? 0 : Double(wins.count) / Double(count)
        let ratio = avgLossAbs == 0 ? (avgWin > 0 ? Double.infinity : 0) : avgWin / avgLossAbs

        let biggestWin = wins.max(by: { $0.pnl < $1.pnl })
        let biggestLoss = losses.min(by: { $0.pnl < $1.pnl })

        return TradeStats(
            count: count,
            net: net,
            wins: wins.count,
            losses: losses.count,
            winRate: winRate,
            grossProfit: grossProfit,
            grossLossAbs: grossLossAbs,
            profitFactor: profitFactor,
            avgWin: avgWin,
            avgLossAbs: avgLossAbs,
            avgWinLossRatio: ratio,
            biggestWin: biggestWin,
            biggestLoss: biggestLoss
        )
    }

    private var currentStats: TradeStats { stats(for: filteredTrades) }

    private func dailySeries(_ list: [NovaTrade]) -> [(date: Date, pnl: Double)] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: list) { cal.startOfDay(for: $0.date) }
        return groups.keys.sorted().map { day in
            (date: day, pnl: groups[day]?.reduce(0) { $0 + $1.pnl } ?? 0)
        }
    }

    private func bucketSeries(_ list: [NovaTrade]) -> [(bucket: TimeBucket, pnl: Double, count: Int)] {
        var totals: [TimeBucket: (Double, Int)] = [:]
        for t in list {
            let b = timeBucket(for: t.date)
            let cur = totals[b] ?? (0, 0)
            totals[b] = (cur.0 + t.pnl, cur.1 + 1)
        }
        return TimeBucket.allCases.map { b in
            let v = totals[b] ?? (0, 0)
            return (bucket: b, pnl: v.0, count: v.1)
        }
    }

    private var horizonTotals: [(name: String, pnl: Double, count: Int)] {
        let buckets: [HorizonFilter] = [.zeroDTE, .daily, .weekly]
        return buckets.map { h in
            let list = scopedTrades.filter { classifyHorizon($0) == h }
            return (name: h.rawValue, pnl: list.reduce(0) { $0 + $1.pnl }, count: list.count)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        // Range pills
                        HStack(spacing: 10) {
                            ForEach(PerfRange.allCases, id: \.self) { r in
                                Button {
                                    withAnimation(.spring()) { range = r }
                                    Haptics.play(.light)
                                } label: {
                                    Text(r.rawValue)
                                        .font(.caption)
                                        .fontWeight(.black)
                                        .foregroundColor(range == r ? theme.background : theme.textPrimary)
                                        .padding(Edge.Set.horizontal, 10)
                                        .padding(.vertical, 8)
                                        .background(range == r ? theme.textPrimary : theme.card)
                                        .cornerRadius(12)
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.border, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(Edge.Set.horizontal)

                        // Horizon filter
                        Picker("Horizon", selection: $horizon) {
                            ForEach(HorizonFilter.allCases, id: \.self) { h in
                                Text(h.rawValue).tag(h)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(Edge.Set.horizontal)

                        // Summary
                        SummaryCard(stats: currentStats, range: range, horizon: horizon)
                            .environmentObject(theme)
                            .padding(Edge.Set.horizontal)

                        // Biggest win / loss
                        HStack(spacing: 12) {
                            TradeExtremeCard(title: "Biggest Profit", trade: currentStats.biggestWin, isLoss: false)
                            TradeExtremeCard(title: "Biggest Loss", trade: currentStats.biggestLoss, isLoss: true)
                        }
                        .padding(Edge.Set.horizontal)

                        // Daily PnL chart
                        ChartCard(title: "Daily P&L", subtitle: "Bars show net P&L per day") {
                            let series = dailySeries(filteredTrades)
                            if series.isEmpty {
                                EmptyStateMini(text: "No trades in this window.")
                            } else {
                                Chart {
                                    ForEach(series, id: \.date) { pt in
                                        BarMark(
                                            x: .value("Day", pt.date),
                                            y: .value("PnL", pt.pnl)
                                        )
                                        .foregroundStyle(pt.pnl >= 0 ? Color.novaGreen : Color.novaRed)
                                    }
                                }
                                .chartXAxis {
                                    AxisMarks(values: .automatic(desiredCount: 4))
                                }
                                .frame(height: 160)
                            }
                        }
                        .padding(Edge.Set.horizontal)

                        // Time-of-day stats
                        ChartCard(title: "Time-based P&L", subtitle: "Morning / Noon / Post-noon buckets") {
                            let buckets = bucketSeries(filteredTrades)
                            Chart {
                                ForEach(buckets, id: \.bucket.id) { b in
                                    BarMark(
                                        x: .value("Bucket", b.bucket.rawValue),
                                        y: .value("PnL", b.pnl)
                                    )
                                    .foregroundStyle(b.pnl >= 0 ? Color.novaGreen : Color.novaRed)
                                }
                            }
                            .frame(height: 150)

                            HStack(spacing: 10) {
                                ForEach(buckets, id: \.bucket.id) { b in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(b.bucket.rawValue.uppercased())
                                            .font(.caption2)
                                            .fontWeight(.bold)
                                            .foregroundColor(theme.textSecondary)
                                        Text(money(b.pnl))
                                            .font(.caption)
                                            .fontWeight(.black)
                                            .foregroundColor(b.pnl >= 0 ? .novaGreen : .novaRed)
                                        Text("\(b.count) trades")
                                            .font(.caption2)
                                            .foregroundColor(theme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.top, 10)
                        }
                        .padding(Edge.Set.horizontal)

                        // Horizon totals (0DTE/Daily/Weekly)
                        ChartCard(title: "Horizon totals", subtitle: "Auto-detected from notes/strategy") {
                            if horizonTotals.allSatisfy({ $0.count == 0 }) {
                                EmptyStateMini(text: "Add tags like “0DTE”, “weekly”, or “daily” in Notes to unlock this.")
                            } else {
                                Chart {
                                    ForEach(horizonTotals, id: \.name) { h in
                                        BarMark(
                                            x: .value("Horizon", h.name),
                                            y: .value("PnL", h.pnl)
                                        )
                                        .foregroundStyle(h.pnl >= 0 ? Color.novaGreen : Color.novaRed)
                                    }
                                }
                                .frame(height: 150)

                                VStack(spacing: 8) {
                                    ForEach(horizonTotals, id: \.name) { h in
                                        HStack {
                                            Text(h.name)
                                                .font(.caption)
                                                .fontWeight(.bold)
                                                .foregroundColor(theme.textPrimary)
                                            Spacer()
                                            Text("\(h.count) trades")
                                                .font(.caption2)
                                                .foregroundColor(theme.textSecondary)
                                            Text(money(h.pnl))
                                                .font(.caption)
                                                .fontWeight(.black)
                                                .foregroundColor(h.pnl >= 0 ? .novaGreen : .novaRed)
                                        }
                                    }
                                }
                                .padding(.top, 10)
                            }
                        }
                        .padding(Edge.Set.horizontal)

                        Spacer(minLength: 20)
                    }
                    .padding(.top, 10)
                }
            }
            .navigationTitle("Performance")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                state.ensureActiveAccount(accounts: accounts.filter { !$0.isArchived })
            }
        }
    }
}

// MARK: - Components

private struct SummaryCard: View {
    @EnvironmentObject var theme: AppTheme
    let stats: PerformanceView.TradeStats
    let range: PerformanceView.PerfRange
    let horizon: PerformanceView.HorizonFilter

    private func pct(_ v: Double) -> String { String(format: "%.0f%%", v * 100) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NET P&L")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundColor(theme.textSecondary)
                    Text(money(stats.net))
                        .font(.system(size: 26, weight: .black, design: .rounded))
                        .foregroundColor(stats.net >= 0 ? .novaGreen : .novaRed)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(range.rawValue) • \(horizon.rawValue)")
                        .font(.caption2)
                        .fontWeight(.bold)
                        .foregroundColor(theme.textSecondary)
                    Text("\(stats.count) trades")
                        .font(.caption2)
                        .foregroundColor(theme.textSecondary)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                StatTile(label: "Win rate", value: pct(stats.winRate))
                StatTile(label: "Profit factor", value: stats.profitFactor.isInfinite ? "∞" : String(format: "%.2f", stats.profitFactor))
                StatTile(label: "Avg win", value: money(stats.avgWin))
                StatTile(label: "Avg loss", value: money(-stats.avgLossAbs))
                StatTile(label: "Win/Loss ratio", value: stats.avgWinLossRatio.isInfinite ? "∞" : String(format: "%.2f", stats.avgWinLossRatio))
                StatTile(label: "Profit ratio", value: stats.losses == 0 ? "∞" : String(format: "%.2f", Double(stats.wins) / Double(stats.losses)))
            }

            HStack(spacing: 10) {
                MiniPill(text: "Wins: \(stats.wins)", color: .novaGreen)
                MiniPill(text: "Losses: \(stats.losses)", color: .novaRed)
                Spacer()
            }
        }
        .padding()
        .modifier(GlossyCard())
    }
}

private struct StatTile: View {
    @EnvironmentObject var theme: AppTheme
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.caption2)
                .fontWeight(.bold)
                .foregroundColor(theme.textSecondary)
            Text(value)
                .font(.system(.body, design: .rounded))
                .fontWeight(.black)
                .foregroundColor(theme.textPrimary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card.opacity(0.7))
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.border, lineWidth: 1))
    }
}

private struct MiniPill: View {
    @EnvironmentObject var theme: AppTheme
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2)
            .fontWeight(.black)
            .foregroundColor(color)
            .padding(Edge.Set.horizontal, 10)
            .padding(.vertical, 6)
            .background(color.opacity(0.12))
            .cornerRadius(999)
            .overlay(RoundedRectangle(cornerRadius: 999).stroke(theme.border, lineWidth: 1))
    }
}

private struct TradeExtremeCard: View {
    @EnvironmentObject var theme: AppTheme
    let title: String
    let trade: NovaTrade?
    let isLoss: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption2)
                .fontWeight(.bold)
                .foregroundColor(theme.textSecondary)

            if let t = trade {
                Text(money(t.pnl))
                    .font(.system(.title3, design: .rounded))
                    .fontWeight(.black)
                    .foregroundColor(isLoss ? .novaRed : .novaGreen)

                HStack(spacing: 8) {
                    Text(t.symbol.uppercased())
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundColor(theme.textPrimary)
                    Spacer()
                    Text(t.date.formatted(.dateTime.month().day()))
                        .font(.caption2)
                        .foregroundColor(theme.textSecondary)
                }
            } else {
                Text("—")
                    .font(.system(.title3, design: .rounded))
                    .fontWeight(.black)
                    .foregroundColor(theme.textSecondary)
                Text("No data")
                    .font(.caption2)
                    .foregroundColor(theme.textSecondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(GlossyCard())
    }
}

private struct ChartCard<Content: View>: View {
    @EnvironmentObject var theme: AppTheme
    let title: String
    let subtitle: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .fontWeight(.black)
                    .foregroundColor(theme.textPrimary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(theme.textSecondary)
            }

            content()
        }
        .padding()
        .modifier(GlossyCard())
    }
}

private struct EmptyStateMini: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundColor(.gray)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
    }
}
