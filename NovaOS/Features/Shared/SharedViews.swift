import SwiftUI
import SwiftData
import Charts
import PhotosUI

struct PillField: View {
    @EnvironmentObject var theme: AppTheme
    let icon: String
    var placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundColor(theme.textSecondary)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.characters)
                .foregroundColor(theme.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(theme.card)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.border, lineWidth: 1))
    }
}

/// ✅ No Add Account button here (per your request). Only switch accounts.
struct AccountsStrip: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState

    let accounts: [NovaAccount]
    let trades: [NovaTrade]

    var body: some View {
        let visible = accounts.filter { !$0.isArchived }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(visible) { a in
                    let isActive = (a.id == state.activeAccountID)
                    let bal = state.balance(account: a, trades: trades)

                    Button {
                        state.setActiveAccount(a.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(a.name)
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundColor(theme.textSecondary)

                            Text(money(bal))
                                .font(.system(size: 16, weight: .black, design: .rounded))
                                .foregroundColor(theme.textPrimary)

                            Text(isActive ? "ACTIVE" : "")
                                .font(.caption2)
                                .fontWeight(.bold)
                                .foregroundColor(.novaGreen)
                                .opacity(isActive ? 1 : 0)
                        }
                        .padding(12)
                        .frame(width: 160, alignment: .leading)
                        .background(theme.card)
                        .cornerRadius(16)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(isActive ? Color.novaGreen : theme.border, lineWidth: isActive ? 2 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
    }
}

struct TotalBalanceHeader: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState

    let accounts: [NovaAccount]
    let trades: [NovaTrade]

    var body: some View {
        let total = state.totalBalanceAllAccounts(accounts: accounts, trades: trades)
        let activeName = NovaLogic.activeAccount(accounts: accounts.filter { !$0.isArchived }, activeId: state.activeAccountID)?.name ?? "—"

        VStack(alignment: .leading, spacing: 6) {
            Text("TOTAL")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(theme.textSecondary)

            Text(money(total))
                .font(.system(size: 36, weight: .black, design: .rounded))
                .foregroundColor(theme.darkMode ? .white : .black)

            Text("Active: \(activeName)")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(theme.textSecondary)
        }
        .padding(.horizontal)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }
}

struct TradeRowCard: View {
    @EnvironmentObject var theme: AppTheme
    let trade: NovaTrade

    var body: some View {
        HStack(spacing: 14) {
            if let id = trade.imageFilename, let ui = ImageStore.load(filename: id) {
                Image(uiImage: ui)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 54, height: 54)
                    .cornerRadius(14)
                    .clipped()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(trade.pnl >= 0 ? Color.novaGreen.opacity(0.14) : Color.novaRed.opacity(0.14))
                        .frame(width: 54, height: 54)
                    Image(systemName: trade.pnl >= 0 ? "arrow.up" : "arrow.down")
                        .font(.system(size: 18, weight: .black))
                        .foregroundColor(trade.pnl >= 0 ? .novaGreen : .novaRed)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(trade.symbol)
                        .font(.headline)
                        .fontWeight(.black)
                        .foregroundColor(theme.textPrimary)

                    NovaBadge(text: trade.strategy, color: trade.pnl >= 0 ? .novaGreen : .novaRed)

                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    Text(trade.date.formatted(.dateTime.month().day().hour().minute()))
                        .font(.caption)
                        .foregroundColor(theme.textSecondary)

                    NovaBadge(text: trade.mood, color: .novaPurple)

                    Spacer(minLength: 0)
                }

                if let p = trade.pricePaid, p > 0 {
                    Text("Price: $\(String(format: "%.2f", p))")
                        .font(.caption2)
                        .foregroundColor(theme.textSecondary)
                }

                if !trade.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(trade.notes)
                        .font(.caption2)
                        .foregroundColor(theme.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Text(money(trade.pnl))
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.black)
                    .foregroundColor(trade.pnl >= 0 ? .novaGreen : .novaRed)

                Text(trade.type.uppercased())
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(theme.textSecondary)
            }
        }
        .padding()
        .modifier(GlossyCard())
    }
}


// MARK: - Execution row actions (Edit/Delete)

struct TradeRowCardMenu: View {
    @EnvironmentObject var theme: AppTheme
    @Environment(\.modelContext) private var context

    let trade: NovaTrade
    let onOpen: () -> Void
    let onEdit: () -> Void


    var isEditingLocked: Bool = false
    var onLocked: () -> Void = {}

    @State private var confirmDelete = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) {
                TradeRowCard(trade: trade)
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    if isEditingLocked { onLocked(); return }
                    onEdit()
                } label: {
                    Label("Edit", systemImage: "pencil")
                }

                Button(role: .destructive) {
                    if isEditingLocked { onLocked(); return }
                    confirmDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundColor(theme.textSecondary)
                    .padding(14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .confirmationDialog("Delete this execution?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(trade)
                try? context.save()
                Haptics.notify(.success)
            }
            Button("Cancel", role: .cancel) { }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                if isEditingLocked { onLocked(); return }
                onEdit()
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(.novaGold)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                if isEditingLocked { onLocked(); return }
                confirmDelete = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

// MARK: - Goals + Balance detail sheets

private enum BalanceRange: String, CaseIterable {
    case d1 = "1D"
    case w1 = "1W"
    case m1 = "1M"
    case m3 = "3M"
    case y1 = "1Y"
    case all = "ALL"
}

struct TotalBalanceDetailSheet: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState
    @Environment(\.dismiss) private var dismiss

    let accounts: [NovaAccount]
    let trades: [NovaTrade]

    @State private var range: BalanceRange = .m1

    private var visibleAccounts: [NovaAccount] { accounts.filter { !$0.isArchived } }

    private var totalStarting: Double {
        visibleAccounts.reduce(0) { $0 + $1.startingBalance }
    }

    private var earliestDate: Date {
        let earliestTrade = trades.map(\.date).min() ?? Date()
        let earliestAcc = visibleAccounts.map(\.createdAt).min() ?? Date()
        return min(earliestTrade, earliestAcc)
    }

    private func series() -> [(t: Date, v: Double)] {
        let cal = Calendar.current
        let now = Date()

        // Total PnL events (across all accounts)
        let accountIds = Set(visibleAccounts.map { $0.id })
        let events = trades
            .filter { accountIds.contains($0.accountId) }
            .sorted(by: { $0.date < $1.date })

        // Compute baseline cumulative pnl by day
        func pnlBefore(_ date: Date) -> Double {
            events.filter { $0.date < date }.reduce(0) { $0 + $1.pnl }
        }

        // Range start
        let start: Date = {
            switch range {
            case .d1:
                return cal.startOfDay(for: now)
            case .w1:
                return cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: now)) ?? cal.startOfDay(for: now)
            case .m1:
                return cal.date(byAdding: .day, value: -29, to: cal.startOfDay(for: now)) ?? cal.startOfDay(for: now)
            case .m3:
                return cal.date(byAdding: .day, value: -89, to: cal.startOfDay(for: now)) ?? cal.startOfDay(for: now)
            case .y1:
                return cal.date(byAdding: .day, value: -364, to: cal.startOfDay(for: now)) ?? cal.startOfDay(for: now)
            case .all:
                return cal.startOfDay(for: earliestDate)
            }
        }()

        let base = totalStarting + pnlBefore(start)

        if range == .d1 {
            // Intraday: step points at each trade time
            var points: [(Date, Double)] = [(start, base)]
            var running = base
            for t in events where t.date >= start {
                running += t.pnl
                points.append((t.date, running))
            }
            // Ensure last point
            if points.last?.0 != now { points.append((now, running)) }
            return points.map { (t: $0.0, v: $0.1) }
        }

        // Daily points
        let days = max(2, cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: now)).day ?? 0 + 1)
        var running = base
        var idx = 0
        var pts: [(Date, Double)] = []

        for i in 0..<days {
            let day = cal.date(byAdding: .day, value: i, to: cal.startOfDay(for: start)) ?? start
            let nextDay = cal.date(byAdding: .day, value: 1, to: day) ?? now

            // Add all events in [day, nextDay)
            while idx < events.count && events[idx].date < nextDay {
                if events[idx].date >= day {
                    running += events[idx].pnl
                }
                idx += 1
            }
            pts.append((day, running))
        }

        // Ensure last point at now
        if let last = pts.last, cal.startOfDay(for: last.0) != cal.startOfDay(for: now) {
            pts.append((now, running))
        }
        return pts.map { (t: $0.0, v: $0.1) }
    }

    private var startValue: Double {
        series().first?.v ?? totalStarting
    }

    private var currentValue: Double {
        state.totalBalanceAllAccounts(accounts: accounts, trades: trades)
    }

    private var delta: Double { currentValue - startValue }

    private var deltaPct: Double {
        guard startValue != 0 else { return 0 }
        return delta / startValue
    }

    var body: some View {
        let s = series()

        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Total Balance")
                            .font(.headline)
                            .fontWeight(.black)
                            .foregroundColor(theme.textPrimary)

                        HStack(alignment: .firstTextBaseline) {
                            Text(money(currentValue))
                                .font(.system(size: 34, weight: .black, design: .rounded))
                                .foregroundColor(theme.textPrimary)

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(delta >= 0 ? "+" : "")\(money(delta))")
                                    .font(.system(size: 16, weight: .black, design: .rounded))
                                    .foregroundColor(delta >= 0 ? .novaGreen : .novaRed)

                                Text("\(deltaPct >= 0 ? "+" : "")\(String(format: "%.2f", abs(deltaPct*100)))%")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundColor(theme.textSecondary)
                            }
                        }

                        Text("Start: \(money(startValue))")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundColor(theme.textSecondary)
                    }
                    .padding(.horizontal)
                    .padding(.top, 10)

                    // Range selector
                    HStack(spacing: 0) {
                        ForEach(BalanceRange.allCases, id: \.self) { r in
                            Button {
                                range = r
                                Haptics.play(.light)
                            } label: {
                                Text(r.rawValue)
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(range == r ? theme.card : theme.fieldFill)
                                    .foregroundColor(theme.textPrimary)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.border, lineWidth: 1))
                    .padding(.horizontal)

                    // Chart
                    VStack(alignment: .leading, spacing: 10) {
                        Chart {
                            ForEach(s, id: \.t) { pt in
                                LineMark(
                                    x: .value("Time", pt.t),
                                    y: .value("Balance", pt.v)
                                )
                                .foregroundStyle(delta >= 0 ? Color.novaGreen : Color.novaRed)
                                PointMark(
                                    x: .value("Time", pt.t),
                                    y: .value("Balance", pt.v)
                                )
                                .opacity(0.01) // keep line clean
                            }

                            RuleMark(y: .value("Start", startValue))
                                .foregroundStyle(theme.border)
                        }
                        .chartYAxis {
                            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                                AxisGridLine().foregroundStyle(theme.border)
                                AxisValueLabel().foregroundStyle(theme.textSecondary)
                            }
                        }
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                                AxisGridLine().foregroundStyle(theme.border)
                                AxisValueLabel().foregroundStyle(theme.textSecondary)
                            }
                        }
                        .frame(height: 260)
                    }
                    .padding()
                    .modifier(GlossyCard())
                    .padding(.horizontal)

                    Spacer()
                }
            }
            .navigationTitle("Balance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }
}

struct GoalsCarouselSheet: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState
    @Environment(\.dismiss) private var dismiss

    let account: NovaAccount?
    let trades: [NovaTrade]
    let challenges: [NovaChallenge]

    @State private var showEdit = false

    private var aid: UUID? { account?.id }

    private var activeGoals: [NovaChallenge] {
        guard let aid else { return [] }
        return challenges
            .filter { $0.accountId == aid && $0.isActive && $0.completedAt == nil }
            .sorted {
                if $0.isPinned != $1.isPinned { return $0.isPinned && !$1.isPinned }
                if $0.sortIndex != $1.sortIndex { return $0.sortIndex < $1.sortIndex }
                return $0.createdAt > $1.createdAt
            }
    }

    private var balance: Double {
        guard let a = account else { return 0 }
        return state.balance(account: a, trades: trades)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Today's Goals")
                                .font(.title3)
                                .fontWeight(.black)
                                .foregroundColor(theme.textPrimary)
                            Spacer()
                            Button("Edit") { showEdit = true }
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundColor(.novaGreen)
                        }
                        .padding(.horizontal)
                        .padding(.top, 10)

                        if activeGoals.isEmpty {
                            Text("No active goals. Add one in Path → Edit.")
                                .foregroundColor(theme.textSecondary)
                                .padding(.horizontal)
                                .padding(.top, 20)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(activeGoals) { g in
                                        GoalCircleCard(goal: g, balance: balance)
                                            .environmentObject(theme)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }

                        Spacer(minLength: 24)
                    }
                }
            }
            .navigationTitle("Goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .sheet(isPresented: $showEdit) {
                if let id = aid {
                    ChallengeEditorSheet(accountId: id)
                        .environmentObject(theme)
                        .environmentObject(state)
                }
            }
        }
    }
}

private struct GoalCircleCard: View {
    @EnvironmentObject var theme: AppTheme
    let goal: NovaChallenge
    let balance: Double

    private var progress: Double { goal.targetBalance > 0 ? min(1.0, balance / goal.targetBalance) : 0 }
    private var todaysMissionAmount: Int { Int((balance * goal.dailyRate).rounded()) }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                Text(goal.title.uppercased())
                    .font(.caption)
                    .fontWeight(.black)
                    .foregroundColor(theme.textSecondary)
                if goal.isPinned {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundColor(.novaGold)
                }
            }

            ZStack {
                Circle().stroke(theme.border, lineWidth: 16)
                Circle()
                    .trim(from: 0, to: min(1.0, progress))
                    .stroke(Color.primaryGradient, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 4) {
                    Text("$\(Int(balance))")
                        .font(.system(size: 22, weight: .black, design: .rounded))
                        .foregroundColor(theme.textPrimary)
                    Text("of $\(Int(goal.targetBalance))")
                        .font(.caption2)
                        .foregroundColor(theme.textSecondary)
                }
            }
            .frame(width: 170, height: 170)

            VStack(spacing: 4) {
                Text("TODAY • \(Int(goal.dailyRate*100))%")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(.novaGold)
                Text("$\(todaysMissionAmount)")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundColor(theme.textPrimary)
            }
        }
        .padding()
        .frame(width: 220)
        .modifier(GlossyCard())
    }
}

