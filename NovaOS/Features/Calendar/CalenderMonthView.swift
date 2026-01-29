import SwiftUI
import SwiftData

struct CalendarMonthView: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState

    @Query(sort: \NovaAccount.createdAt, order: .reverse) private var accounts: [NovaAccount]
    @Query(sort: \NovaTrade.date, order: .reverse) private var trades: [NovaTrade]

    @State private var monthStart: Date = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    @State private var selectedDay: Date? = nil

    private var cal: Calendar { Calendar.current }
    private var monthTitle: String { monthStart.formatted(.dateTime.month(.wide).year()) }
    private var monthEnd: Date { cal.date(byAdding: .month, value: 1, to: monthStart) ?? Date() }

    private func shiftMonth(_ delta: Int) {
        if let next = cal.date(byAdding: .month, value: delta, to: monthStart),
           let start = cal.dateInterval(of: .month, for: next)?.start {
            monthStart = start
        }
    }

    private func weeksFromGrid(_ grid: [Date?]) -> [[Date?]] {
        stride(from: 0, to: grid.count, by: 7).map {
            let end = min($0 + 7, grid.count)
            var slice = Array(grid[$0..<end])
            while slice.count < 7 { slice.append(nil) }
            return slice
        }
    }

    private func pnlLabel(_ pnl: Double) -> String {
        if pnl == 0 { return "" }
        let v = Int(abs(pnl).rounded())
        return pnl > 0 ? "+$\(v)" : "-$\(v)"
    }

    private func dayFill(_ pnl: Double) -> Color {
        if pnl > 0 { return Color.novaGreen.opacity(theme.darkMode ? 0.30 : 0.18) }
        if pnl < 0 { return Color.novaRed.opacity(theme.darkMode ? 0.30 : 0.18) }
        return theme.fieldFill.opacity(theme.darkMode ? 1.0 : 0.9)
    }

    private func totalFill(_ pnl: Double) -> Color {
        if pnl > 0 { return Color.novaGreen.opacity(theme.darkMode ? 0.25 : 0.15) }
        if pnl < 0 { return Color.novaRed.opacity(theme.darkMode ? 0.25 : 0.15) }
        return theme.fieldFill.opacity(theme.darkMode ? 1.0 : 0.9)
    }

    private func daysGrid() -> [Date?] {
        let first = monthStart
        let weekday = cal.component(.weekday, from: first) // 1..7
        let leading = (weekday - cal.firstWeekday + 7) % 7

        var days: [Date?] = Array(repeating: nil, count: leading)

        let range = cal.range(of: .day, in: .month, for: first) ?? 1..<2
        for d in range {
            if let date = cal.date(bySetting: .day, value: d, of: first) {
                days.append(date)
            }
        }
        while days.count % 7 != 0 { days.append(nil) }
        return days
    }

    var body: some View {
        let active = NovaLogic.activeAccount(accounts: accounts.filter { !$0.isArchived }, activeId: state.activeAccountID)
        let aid = active?.id

        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {

                        HStack {
                            Button { shiftMonth(-1) } label: {
                                Image(systemName: "chevron.left")
                                    .foregroundColor(theme.textPrimary)
                                    .padding(10)
                                    .background(theme.card)
                                    .cornerRadius(12)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.border, lineWidth: 1))
                            }

                            Spacer()

                            Text(monthTitle)
                                .font(.title3)
                                .fontWeight(.black)
                                .foregroundColor(theme.textPrimary)

                            Spacer()

                            Button { shiftMonth(1) } label: {
                                Image(systemName: "chevron.right")
                                    .foregroundColor(theme.textPrimary)
                                    .padding(10)
                                    .background(theme.card)
                                    .cornerRadius(12)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.border, lineWidth: 1))
                            }
                        }
                        .padding(.horizontal)
                        .padding(.top, 8)

                        AccountsStrip(accounts: accounts, trades: trades)
                            .environmentObject(theme)
                            .environmentObject(state)
                        VStack(spacing: 10) {
                            let grid = daysGrid()
                            let weeks = weeksFromGrid(grid)

                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 8), spacing: 8) {

                                ForEach(["S","M","T","W","T","F","S","Wk"], id: \.self) { w in
                                    Text(w)
                                        .font(.caption2)
                                        .fontWeight(.bold)
                                        .foregroundColor(theme.textSecondary)
                                }

                                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                                    ForEach(0..<7, id: \.self) { idx in
                                        if let d = week[idx], let aid {
                                            let pnl = NovaLogic.pnl(forDay: d, trades: trades, accountId: aid)
                                            Button {
                                                selectedDay = d
                                            } label: {
                                                VStack(spacing: 6) {
                                                    Text("\(cal.component(.day, from: d))")
                                                        .font(.system(size: 12, weight: .bold))
                                                        .foregroundColor(theme.textPrimary)

                                                    Text(pnlLabel(pnl))
                                                        .font(.system(size: 10, weight: .black, design: .rounded))
                                                        .foregroundColor(pnl > 0 ? .novaGreen : (pnl < 0 ? .novaRed : theme.textSecondary))
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.7)
                                                }
                                                .frame(height: 44)
                                                .frame(maxWidth: .infinity)
                                                .background(dayFill(pnl))
                                                .cornerRadius(12)
                                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.border, lineWidth: 1))
                                            }
                                            .buttonStyle(.plain)
                                        } else {
                                            Color.clear.frame(height: 44)
                                        }
                                    }

                                    if let aid {
                                        let weekSum = week.compactMap { $0 }.reduce(0.0) { $0 + NovaLogic.pnl(forDay: $1, trades: trades, accountId: aid) }
                                        VStack(spacing: 6) {
                                            Text("Σ")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundColor(theme.textSecondary)

                                            Text(pnlLabel(weekSum))
                                                .font(.system(size: 10, weight: .black, design: .rounded))
                                                .foregroundColor(weekSum > 0 ? .novaGreen : (weekSum < 0 ? .novaRed : theme.textSecondary))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.7)
                                        }
                                        .frame(height: 44)
                                        .frame(maxWidth: .infinity)
                                        .background(totalFill(weekSum))
                                        .cornerRadius(12)
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.border, lineWidth: 1))
                                    } else {
                                        Color.clear.frame(height: 44)
                                    }
                                }
                            }
                        }
                        .padding()
                        .modifier(GlossyCard())
                        .padding(.horizontal)

                        Spacer(minLength: 20)
                    }
                }
            }
            .navigationTitle("Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: Binding(
                get: { selectedDay.map { DayBox(day: $0) } },
                set: { _ in selectedDay = nil }
            )) { box in
                DayTradesSheet(day: box.day)
                    .environmentObject(theme)
                    .environmentObject(state)
            }
            .onAppear {
                state.ensureActiveAccount(accounts: accounts.filter { !$0.isArchived })
            }
        }
    }
}

struct DayBox: Identifiable {
    let id = UUID()
    let day: Date
}

struct DayTradesSheet: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \NovaAccount.createdAt, order: .reverse) private var accounts: [NovaAccount]
    @Query(sort: \NovaTrade.date, order: .reverse) private var trades: [NovaTrade]

    let day: Date

    @State private var tradeDetail: NovaTrade? = nil
    @State private var tradeToEdit: NovaTrade? = nil

    var body: some View {
        let active = NovaLogic.activeAccount(accounts: accounts.filter { !$0.isArchived }, activeId: state.activeAccountID)
        let aid = active?.id ?? UUID()
        let list = NovaLogic.trades(forDay: day, trades: trades, accountId: aid)
        let pnl = NovaLogic.pnl(forDay: day, trades: trades, accountId: aid)

        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        HStack {
                            Text(day.formatted(.dateTime.month().day().year()))
                                .font(.title3)
                                .fontWeight(.black)
                                .foregroundColor(theme.textPrimary)
                            Spacer()
                            Text(money(pnl))
                                .font(.system(size: 18, weight: .black, design: .rounded))
                                .foregroundColor(pnl >= 0 ? .novaGreen : .novaRed)
                        }
                        .padding(.horizontal)

                        if list.isEmpty {
                            Text("No trades for this day.")
                                .foregroundColor(theme.textSecondary)
                                .padding(.top, 30)
                        } else {
                            VStack(spacing: 12) {
                                ForEach(list) { t in
                                    TradeRowCardMenu(
                                        trade: t,
                                        onOpen: { tradeDetail = t; tradeToEdit = nil },
                                        onEdit: { tradeToEdit = t; tradeDetail = nil }
                                    )
                                }
                            }
                            .padding(.horizontal)
                        }

                        Spacer(minLength: 20)
                    }
                    .padding(.top, 10)
                }
            }
            .navigationTitle("Day Trades")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .sheet(item: $tradeToEdit) { t in
                TradeEditorView(mode: .edit, existing: t)
                    .environmentObject(theme)
                    .environmentObject(state)
            }
            .sheet(item: $tradeDetail) { t in
                TradeQuickDetailSheet(trade: t)
                    .environmentObject(theme)
                    .environmentObject(state)
            }
        }
    }
}
