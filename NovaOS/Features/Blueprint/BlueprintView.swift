import SwiftUI
import SwiftData

struct BlueprintView: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState
    @Environment(\.modelContext) private var context

    // NovaTradePlan stores its timestamp as `createdAt` (not `date`).
    @Query(sort: \NovaTradePlan.createdAt, order: .reverse) private var plans: [NovaTradePlan]

    // Needed to compute realized P&L per plan and show matched executions.
    @Query(sort: \NovaTrade.date, order: .reverse) private var trades: [NovaTrade]

    @State private var showAdd = false
    @State private var planDetail: NovaTradePlan? = nil
    @State private var planToEdit: NovaTradePlan? = nil

    @State private var showBoughtPrompt = false
    @State private var showSoldPrompt = false
    @State private var promptPriceText = ""

    private var aid: UUID? { state.activeAccountID }

    // Explicit initializer keeps `BlueprintView()` usable from other files even when this view
    // contains private stored properties (Swift would otherwise synthesize a private memberwise init).
    init() {}

    private var filteredPlans: [NovaTradePlan] {
        guard let aid else { return [] }
        return plans.filter { $0.accountId == aid }
    }

    private var statusCounts: (planned: Int, bought: Int, sold: Int) {
        let planned = filteredPlans.filter { $0.status == .planned }.count
        let bought = filteredPlans.filter { $0.status == .bought }.count
        let sold = filteredPlans.filter { $0.status == .sold }.count
        return (planned, bought, sold)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Text("Blueprint")
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .foregroundColor(theme.textPrimary)
                        Spacer()
                        Button {
                            showAdd = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                                .foregroundColor(.novaGreen)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 6)

                    HStack(spacing: 10) {
                        StatusChip(label: "Planned", value: statusCounts.planned, tint: .novaGreen)
                        StatusChip(label: "Bought", value: statusCounts.bought, tint: .novaBlue)
                        StatusChip(label: "Sold", value: statusCounts.sold, tint: .novaPurple)
                    }
                    .padding(.horizontal)

                    VStack(spacing: 10) {
                        ForEach(filteredPlans) { p in
                            PlanCard(plan: p, trades: trades)
                                .onTapGesture {
                                    planDetail = p
                                    planToEdit = nil
                                }
                                .contextMenu {
                                    Button {
                                        planToEdit = p
                                    } label: {
                                        Label("Edit", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        context.delete(p)
                                        try? context.save()
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                        if filteredPlans.isEmpty {
                            Text("No plans yet. Tap + to add a blueprint.")
                                .font(.subheadline)
                                .foregroundColor(theme.textSecondary)
                                .padding(.vertical, 20)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 20)
                }
            }
            .navigationBarHidden(true)
        }
        .sheet(isPresented: $showAdd) {
            AddPlanView()
                .environmentObject(theme)
                .environmentObject(state)
        }
        .sheet(item: $planToEdit) { p in
            EditPlanView(plan: p)
                .environmentObject(theme)
                .environmentObject(state)
        }
        .sheet(item: $planDetail) { p in
            PlanDetailSheet(
                plan: p,
                trades: trades,
                onRequestEdit: {
                    planToEdit = p
                },
                onRequestBoughtPrompt: {
                    promptPriceText = ""
                    showBoughtPrompt = true
                },
                onRequestSoldPrompt: {
                    promptPriceText = ""
                    showSoldPrompt = true
                }
            )
            .environmentObject(theme)
            .environmentObject(state)
        }
        .alert("Bought price?", isPresented: $showBoughtPrompt) {
            TextField("Price", text: $promptPriceText)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) { }
            Button("Save") {
                guard let p = planDetail else { return }
                let v = Double(promptPriceText.replacingOccurrences(of: ",", with: ".")) ?? 0
                p.boughtPrice = v
                p.boughtAt = Date()
                p.status = .bought
                try? context.save()
            }
        } message: {
            Text("Enter the fill price for the buy.")
        }
        .alert("Sold price?", isPresented: $showSoldPrompt) {
            TextField("Price", text: $promptPriceText)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) { }
            Button("Save") {
                guard let p = planDetail else { return }
                let v = Double(promptPriceText.replacingOccurrences(of: ",", with: ".")) ?? 0
                p.soldPrice = v
                p.soldAt = Date()
                p.status = .sold
                try? context.save()
            }
        } message: {
            Text("Enter the fill price for the sell.")
        }
    }
}

struct StatusChip: View {
    @EnvironmentObject var theme: AppTheme
    let label: String
    let value: Int
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(theme.textSecondary)

            Text("\(value)")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundColor(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(tint.opacity(theme.darkMode ? 0.20 : 0.12))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tint.opacity(theme.darkMode ? 0.30 : 0.18), lineWidth: 1))
        .cornerRadius(14)
    }
}

private struct PlanCard: View {
    @EnvironmentObject var theme: AppTheme
    @Bindable var plan: NovaTradePlan
    let trades: [NovaTrade]

    private var realizedPnL: Double {
        trades.filter { $0.symbol.uppercased() == plan.symbol.uppercased() && $0.accountId == plan.accountId }
            .reduce(0) { $0 + $1.pnl }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(plan.symbol)
                    .font(.title2)
                    .fontWeight(.black)
                    .foregroundColor(theme.textPrimary)

                Spacer()

                NovaBadge(text: plan.status.rawValue, color: plan.status == .sold ? .novaPurple : .novaGreen)
            }

            HStack(spacing: 16) {
                tile("ENTRY", plan.entry, theme.textPrimary)
                tile("STOP", plan.stop, .novaRed)
                tile("TARGET", plan.target, .novaGreen)
            }

            HStack {
                Text("Real P&L:")
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(theme.textSecondary)
                Text(money(realizedPnL))
                    .font(.system(size: 14, weight: .black, design: .rounded))
                    .foregroundColor(realizedPnL >= 0 ? .novaGreen : .novaRed)
                Spacer()
            }

            if let bp = plan.boughtPrice {
                Text("Bought: $\(String(format: "%.2f", bp))")
                    .font(.caption2)
                    .foregroundColor(theme.textSecondary)
            }
            if let sp = plan.soldPrice {
                Text("Sold: $\(String(format: "%.2f", sp))")
                    .font(.caption2)
                    .foregroundColor(theme.textSecondary)
            }

            Text(plan.thesis)
                .font(.caption)
                .foregroundColor(theme.textSecondary)
                .lineLimit(2)
        }
        .padding()
        .modifier(GlossyCard())
    }

    private func tile(_ title: String, _ v: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundColor(theme.textSecondary).fontWeight(.bold)
            Text(String(format: "%.2f", v)).font(.headline).fontWeight(.black).foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AddPlanView: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \NovaAccount.createdAt, order: .reverse) private var accounts: [NovaAccount]

    @State private var symbol = ""
    @State private var entry = ""
    @State private var stop = ""
    @State private var target = ""
    @State private var thesis = ""
    @State private var status: PlanStatus = .planned

    private var activeAccountId: UUID {
        let active = NovaLogic.activeAccount(accounts: accounts.filter { !$0.isArchived }, activeId: state.activeAccountID)
        return active?.id ?? accounts.first?.id ?? UUID()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Ticker") { TextField("Symbol", text: $symbol) }
                Section("Levels") {
                    TextField("Entry", text: $entry).keyboardType(.decimalPad)
                    TextField("Stop", text: $stop).keyboardType(.decimalPad)
                    TextField("Target", text: $target).keyboardType(.decimalPad)
                }
                Section("Status") {
                    Picker("Status", selection: $status) {
                        ForEach(PlanStatus.allCases, id: \.self) { s in Text(s.rawValue).tag(s) }
                    }
                }
                Section("Thesis") { TextEditor(text: $thesis).frame(minHeight: 120) }
            }
            .navigationTitle("New Plan")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let sym = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        if let e = Double(entry), let s = Double(stop), let t = Double(target), !sym.isEmpty {
                            let p = NovaTradePlan(accountId: activeAccountId, symbol: sym, entry: e, stop: s, target: t, thesis: thesis, status: status)
                            context.insert(p)
                            try? context.save()
                            dismiss()
                        } else { Haptics.notify(.error) }
                    }.fontWeight(.bold)
                }
            }
        }
    }
}

struct EditPlanView: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let plan: NovaTradePlan

    @State private var symbol = ""
    @State private var entry = ""
    @State private var stop = ""
    @State private var target = ""
    @State private var thesis = ""
    @State private var status: PlanStatus = .planned

    var body: some View {
        NavigationStack {
            Form {
                Section("Ticker") { TextField("Symbol", text: $symbol) }
                Section("Levels") {
                    TextField("Entry", text: $entry).keyboardType(.decimalPad)
                    TextField("Stop", text: $stop).keyboardType(.decimalPad)
                    TextField("Target", text: $target).keyboardType(.decimalPad)
                }
                Section("Status") {
                    Picker("Status", selection: $status) {
                        ForEach(PlanStatus.allCases, id: \.self) { s in Text(s.rawValue).tag(s) }
                    }
                }
                Section("Thesis") { TextEditor(text: $thesis).frame(minHeight: 120) }
            }
            .navigationTitle("Edit Plan")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Update") {
                        let sym = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        if let e = Double(entry), let s = Double(stop), let t = Double(target), !sym.isEmpty {
                            plan.symbol = sym
                            plan.entry = e
                            plan.stop = s
                            plan.target = t
                            plan.thesis = thesis
                            plan.status = status
                            try? context.save()
                            dismiss()
                        } else { Haptics.notify(.error) }
                    }.fontWeight(.bold)
                }
            }
            .onAppear {
                symbol = plan.symbol
                entry = String(format: "%.2f", plan.entry)
                stop = String(format: "%.2f", plan.stop)
                target = String(format: "%.2f", plan.target)
                thesis = plan.thesis
                status = plan.status
            }
        }
    }
}

struct PlanDetailSheet: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Bindable var plan: NovaTradePlan
    let trades: [NovaTrade]
    let onRequestEdit: () -> Void
    let onRequestBoughtPrompt: () -> Void
    let onRequestSoldPrompt: () -> Void

    private var matchingTrades: [NovaTrade] {
        trades.filter { $0.accountId == plan.accountId && $0.symbol.uppercased() == plan.symbol.uppercased() }
            .sorted(by: { $0.date > $1.date })
    }

    private var realizedPnL: Double { matchingTrades.reduce(0) { $0 + $1.pnl } }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 12) {
                        PlanCard(plan: plan, trades: trades)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Status")
                                .font(.headline)
                                .foregroundColor(theme.textPrimary)

                            HStack(spacing: 10) {
                                Button {
                                    // Planned
                                    plan.status = .planned
                                    plan.boughtPrice = nil
                                    plan.boughtAt = nil
                                    plan.soldPrice = nil
                                    plan.soldAt = nil
                                    try? context.save()
                                } label: {
                                    Text("Planned")
                                        .fontWeight(.bold)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(plan.status == .planned ? theme.card : theme.fieldFill)
                                        .cornerRadius(12)
                                }

                                Button {
                                    // ✅ Prompt Bought price
                                    onRequestBoughtPrompt()
                                } label: {
                                    Text("Bought")
                                        .fontWeight(.bold)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(plan.status == .bought ? theme.card : theme.fieldFill)
                                        .cornerRadius(12)
                                }

                                Button {
                                    // ✅ Prompt Sold price
                                    onRequestSoldPrompt()
                                } label: {
                                    Text("Sold")
                                        .fontWeight(.bold)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(plan.status == .sold ? theme.card : theme.fieldFill)
                                        .cornerRadius(12)
                                }
                            }
                        }
                        .padding()
                        .modifier(GlossyCard())
                        .padding(.horizontal)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Real Trade P&L")
                                .font(.headline)
                                .foregroundColor(theme.textPrimary)

                            Text(money(realizedPnL))
                                .font(.system(size: 22, weight: .black, design: .rounded))
                                .foregroundColor(realizedPnL >= 0 ? .novaGreen : .novaRed)

                            if let bp = plan.boughtPrice {
                                Text("Bought at: $\(String(format: "%.2f", bp))  •  \(plan.boughtAt?.formatted(.dateTime.month().day()) ?? "")")
                                    .font(.caption)
                                    .foregroundColor(theme.textSecondary)
                            }
                            if let sp = plan.soldPrice {
                                Text("Sold at: $\(String(format: "%.2f", sp))  •  \(plan.soldAt?.formatted(.dateTime.month().day()) ?? "")")
                                    .font(.caption)
                                    .foregroundColor(theme.textSecondary)
                            }
                        }
                        .padding()
                        .modifier(GlossyCard())
                        .padding(.horizontal)

                        VStack(spacing: 12) {
                            ForEach(matchingTrades) { t in
                                TradeRowCard(trade: t)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 20)
                    }
                    .padding(.top, 10)
                    .id(plan.id)
                }
            }
            .navigationTitle("Plan")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Edit") { onRequestEdit() }.fontWeight(.bold) }
            }
        }
    }
}

