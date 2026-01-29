import SwiftUI
import SwiftData
import PhotosUI
import UIKit

struct TradesView: View {
    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState

    @Query(sort: \NovaAccount.createdAt, order: .reverse) private var accounts: [NovaAccount]
    @Query(sort: \NovaTrade.date, order: .reverse) private var trades: [NovaTrade]

    @State private var monthStart: Date = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    @State private var searchSymbol: String = ""

    enum ResultFilter: String, CaseIterable { case all = "All", profit = "Profit", loss = "Loss" }
    @State private var resultFilter: ResultFilter = .all

    private var cal: Calendar { Calendar.current }
    private var monthTitle: String { monthStart.formatted(.dateTime.month(.wide).year()) }
    private var monthEnd: Date { cal.date(byAdding: .month, value: 1, to: monthStart) ?? Date() }

    @State private var showAdd = false
    @State private var tradeDetail: NovaTrade? = nil
    @State private var tradeToEdit: NovaTrade? = nil
    @State private var showShieldAlert = false

    private func shiftMonth(_ delta: Int) {
        if let next = cal.date(byAdding: .month, value: delta, to: monthStart),
           let start = cal.dateInterval(of: .month, for: next)?.start {
            monthStart = start
        }
    }

    private var activeAccountId: UUID {
        let active = NovaLogic.activeAccount(accounts: accounts.filter { !$0.isArchived }, activeId: state.activeAccountID)
        return active?.id ?? accounts.first?.id ?? UUID()
    }

    private var filteredTrades: [NovaTrade] {
        trades.filter { t in
            guard t.accountId == activeAccountId else { return false }
            if !(t.date >= monthStart && t.date < monthEnd) { return false }
            let s = searchSymbol.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty, !t.symbol.localizedCaseInsensitiveContains(s) { return false }
            switch resultFilter {
            case .all: return true
            case .profit: return t.pnl > 0
            case .loss: return t.pnl < 0
            }
        }
    }

    private var monthPnL: Double { filteredTrades.reduce(0) { $0 + $1.pnl } }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                VStack(spacing: 12) {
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
                            .font(.headline)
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
                    .padding(.top, 10)

                    AccountsStrip(accounts: accounts, trades: trades)
                        .environmentObject(theme)
                        .environmentObject(state)

                    HStack {
                        PillField(icon: "magnifyingglass", placeholder: "Search symbol…", text: $searchSymbol)
                        Button { showAdd = true } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                                .foregroundColor(.novaGreen)
                        }
                    }
                    .padding(.horizontal)

                    Picker("Filter", selection: $resultFilter) {
                        ForEach(ResultFilter.allCases, id: \.self) { f in Text(f.rawValue).tag(f) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    HStack {
                        Text("Month P&L:")
                            .foregroundColor(theme.textSecondary)
                            .font(.subheadline)
                            .fontWeight(.bold)
                        Text(money(monthPnL))
                            .foregroundColor(monthPnL >= 0 ? .novaGreen : .novaRed)
                            .font(.system(size: 18, weight: .black, design: .rounded))
                        Spacer()
                        Text("\(filteredTrades.count) trades")
                            .foregroundColor(theme.textSecondary)
                            .font(.caption)
                            .fontWeight(.bold)
                    }
                    .padding(.horizontal)

                    List {
                        if filteredTrades.isEmpty {
                            Text("No trades in this month.")
                                .foregroundColor(theme.textSecondary)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .padding(.vertical, 30)
                        } else {
                            ForEach(filteredTrades) { t in
                                TradeRowCardMenu(
                                    trade: t,
                                    onOpen: {
                                        tradeDetail = t
                                        tradeToEdit = nil
                                    },
                                    onEdit: {
                                        tradeToEdit = t
                                        tradeDetail = nil
                                    },
                                    isEditingLocked: state.isShieldEnabled && state.isIronDomeActive,
                                    onLocked: {
                                        Haptics.notify(.warning)
                                        showShieldAlert = true
                                    }
                                )
                                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)

                }
            }
            .navigationTitle("Trades")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                state.ensureActiveAccount(accounts: accounts.filter { !$0.isArchived })
            }
            .sheet(isPresented: $showAdd) {
                TradeEditorView(mode: .add, existing: nil)
                    .environmentObject(theme)
                    .environmentObject(state)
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
            .alert("Iron Dome Active", isPresented: $showShieldAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Disable Iron Dome in Cockpit to edit/delete executions.")
            }
        }
    }
}

// MARK: - Trade Editor + Detail

struct TradeEditorView: View {
    enum Mode { case add, edit }

    @EnvironmentObject var theme: AppTheme
    @EnvironmentObject var state: NovaAppState
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \NovaAccount.createdAt, order: .reverse) private var accounts: [NovaAccount]
    @Query(sort: \NovaTrade.date, order: .reverse) private var allTrades: [NovaTrade]

    let mode: Mode
    let existing: NovaTrade?

    @State private var symbol: String = ""
    @State private var tradeType: String = "Call"
    @State private var strategy: String = "Breakout"
    @State private var mood: String = "Zen"
    @State private var date: Date = Date()

    @State private var isProfit: Bool = true
    @State private var pnlAmount: String = ""
    @State private var pricePaid: String = ""
    @State private var notes: String = ""

    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var selectedImageData: Data? = nil

    private let tradeTypes = ["Call", "Put", "Stock"]
    private let strategies = ["Breakout", "Reversal", "Trend", "Lotto"]
    private let moods = ["Zen", "Calm", "Focused", "FOMO", "Greed", "Tilt", "Revenge"]

    private var activeAccountId: UUID {
        let active = NovaLogic.activeAccount(accounts: accounts.filter { !$0.isArchived }, activeId: state.activeAccountID)
        return active?.id ?? accounts.first?.id ?? UUID()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {

                    block(title: "Execution") {
                        TextField("PLTR", text: $symbol)
                            .textInputAutocapitalization(.characters)

                        menuRow("Type", selection: $tradeType, options: tradeTypes)

                        DatePicker("Time", selection: $date)
                    }

                    block(title: "P&L") {
                        Picker("", selection: $isProfit) {
                            Text("Profit").tag(true)
                            Text("Loss").tag(false)
                        }
                        .pickerStyle(.segmented)

                        TextField("PnL Amount", text: $pnlAmount)
                            .keyboardType(.decimalPad)

                        TextField("Price/Premium (optional)", text: $pricePaid)
                            .keyboardType(.decimalPad)
                    }

                    block(title: "Setup") {
                        menuRow("Strategy", selection: $strategy, options: strategies)
                        menuRow("Mood", selection: $mood, options: moods)
                    }

                    block(title: "Chart (optional)") {
                        PhotosPicker(selection: $selectedItem, matching: .images) {
                            HStack {
                                Image(systemName: "photo.on.rectangle.angled")
                                Text(selectedImageData == nil ? "Upload Image" : "Image Selected ✅")
                                Spacer()
                            }
                        }
                        .onChange(of: selectedItem) { _, newItem in
                            Task {
                                guard let newItem else { return }
                                if let data = try? await newItem.loadTransferable(type: Data.self) {
                                    selectedImageData = data
                                }
                            }
                        }
                    }

                    block(title: "Notes") {
                        TextEditor(text: $notes)
                            .frame(minHeight: 120)
                    }
                }
                .padding()
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle(mode == .add ? "Add Execution" : "Edit Execution")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode == .add ? "Save" : "Update") { save() }
                        .foregroundColor(.novaGreen)
                        .fontWeight(.bold)
                }
            }
            .onAppear { loadExistingIfNeeded() }
        }
    }

    private func block<Content: View>(title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption).bold()
                .foregroundColor(theme.textSecondary)

            VStack(alignment: .leading, spacing: 10) {
                content()
                    .foregroundColor(theme.textPrimary)
                    .padding(12)
                    .background(theme.fieldFill)
                    .cornerRadius(14)
            }
        }
        .padding()
        .modifier(GlossyCard())
    }

    private func menuRow(_ title: String, selection: Binding<String>, options: [String]) -> some View {
        Menu {
            ForEach(options, id: \.self) { opt in
                Button(opt) { selection.wrappedValue = opt }
            }
        } label: {
            HStack {
                Text("\(title): ").foregroundColor(theme.textSecondary).fontWeight(.bold)
                Text(selection.wrappedValue).fontWeight(.black)
                Spacer()
                Image(systemName: "chevron.down").font(.caption).foregroundColor(theme.textSecondary)
            }
        }
    }

    private func loadExistingIfNeeded() {
        guard let t = existing else { return }
        symbol = t.symbol
        tradeType = t.type
        strategy = t.strategy
        mood = t.mood
        date = t.date
        notes = t.notes
        isProfit = t.pnl >= 0
        pnlAmount = String(format: "%.2f", abs(t.pnl))
        if let pp = t.pricePaid { pricePaid = String(format: "%.2f", pp) }
    }

    private func save() {
        if state.isShieldEnabled && state.isIronDomeActive {
            Haptics.notify(.error)
            dismiss()
            return
        }

        let amt = Double(pnlAmount.replacingOccurrences(of: ",", with: ".")) ?? 0
        let pnl = isProfit ? amt : -amt
        let pp = Double(pricePaid.replacingOccurrences(of: ",", with: "."))

        let sym = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !sym.isEmpty else { Haptics.notify(.error); return }

        var imageName: String? = existing?.imageFilename
        if let data = selectedImageData {
            imageName = ImageStore.saveJPEG(data)
        }

        if mode == .add {
            let t = NovaTrade(
                accountId: activeAccountId,
                symbol: sym,
                type: tradeType,
                pnl: pnl,
                date: date,
                notes: notes,
                strategy: strategy,
                mood: mood,
                imageFilename: imageName,
                pricePaid: pp
            )
            context.insert(t)
        } else if let t = existing {
            t.accountId = activeAccountId
            t.symbol = sym
            t.type = tradeType
            t.pnl = pnl
            t.date = date
            t.notes = notes
            t.strategy = strategy
            t.mood = mood
            t.imageFilename = imageName
            t.pricePaid = pp
        }

        try? context.save()

        // ✅ restore IronDome + Tilt behaviors
        let todayPnL = NovaLogic.todaysPnL(trades: allTrades, accountId: activeAccountId)
        state.checkIronDomeRules(todaysPnL: todayPnL)
        if ["TILT", "REVENGE", "FOMO"].contains(mood.uppercased()) { state.triggerTiltLock() }

        // ✅ auto-advance path
        ChallengeEngine.checkAutoAdvance(context: context, accountId: activeAccountId)

        Haptics.notify(.success)
        dismiss()
    }
}

struct TradeQuickDetailSheet: View {
    @EnvironmentObject var theme: AppTheme
    @Environment(\.dismiss) private var dismiss

    let trade: NovaTrade

    @State private var showImageViewer = false

    private var uiImage: UIImage? {
        guard let name = trade.imageFilename else { return nil }
        return ImageStore.load(filename: name)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        ExecutionHeaderCard(trade: trade)
                            .environmentObject(theme)

                        if let img = uiImage {
                            ExecutionImageCard(image: img) {
                                showImageViewer = true
                            }
                            .environmentObject(theme)
                        }

                        ExecutionNotesCard(notes: trade.notes)
                            .environmentObject(theme)

                        Spacer(minLength: 10)
                    }
                    .padding()
                }
            }
            .navigationTitle("Execution")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .fullScreenCover(isPresented: $showImageViewer) {
                Group {
                    if let img = uiImage {
                        FullscreenImageViewer(image: img)
                            .environmentObject(theme)
                    } else {
                        EmptyView()
                    }
                }
            }
        }
    }
}

private struct ExecutionHeaderCard: View {
    @EnvironmentObject var theme: AppTheme
    let trade: NovaTrade

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(trade.symbol.uppercased())
                        .font(.title2)
                        .fontWeight(.black)
                        .foregroundColor(theme.textPrimary)

                    Text(trade.date.formatted(.dateTime.month().day().year().hour().minute()))
                        .font(.caption)
                        .foregroundColor(theme.textSecondary)
                }

                Spacer()

                Text(money(trade.pnl))
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundColor(trade.pnl >= 0 ? .novaGreen : .novaRed)
            }

            HStack(spacing: 8) {
                NovaBadge(text: trade.type.uppercased(), color: theme.textSecondary)
                NovaBadge(text: trade.strategy, color: trade.pnl >= 0 ? .novaGreen : .novaRed)
                NovaBadge(text: trade.mood, color: .novaPurple)
                Spacer()
            }

            if let p = trade.pricePaid, p > 0 {
                Text("Price paid: $\(String(format: "%.2f", p))")
                    .font(.caption2)
                    .foregroundColor(theme.textSecondary)
            }
        }
        .padding()
        .modifier(GlossyCard())
    }
}

private struct ExecutionImageCard: View {
    @EnvironmentObject var theme: AppTheme
    let image: UIImage
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SCREENSHOT")
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(theme.textSecondary)
                Spacer()
                Text("Tap to view full size")
                    .font(.caption2)
                    .foregroundColor(theme.textSecondary)
            }

            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .cornerRadius(16)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.border, lineWidth: 1))
        }
        .padding()
        .modifier(GlossyCard())
        .onTapGesture {
            Haptics.play(.light)
            onOpen()
        }
    }
}

private struct ExecutionNotesCard: View {
    @EnvironmentObject var theme: AppTheme
    let notes: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("NOTES")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(theme.textSecondary)

            Text(notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : notes)
                .foregroundColor(theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(theme.card)
                .cornerRadius(16)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.border, lineWidth: 1))
        }
        .padding()
        .modifier(GlossyCard())
    }
}

private struct FullscreenImageViewer: View {
    @EnvironmentObject var theme: AppTheme
    @Environment(\.dismiss) private var dismiss

    let image: UIImage

    @State private var baseScale: CGFloat = 1
    @State private var baseOffset: CGSize = .zero
    @GestureState private var pinchScale: CGFloat = 1
    @GestureState private var dragOffset: CGSize = .zero

    private var scale: CGFloat { min(max(baseScale * pinchScale, 1), 6) }
    private var offset: CGSize { CGSize(width: baseOffset.width + dragOffset.width, height: baseOffset.height + dragOffset.height) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(scale)
                .offset(offset)
                .gesture(
                    MagnificationGesture()
                        .updating($pinchScale) { value, state, _ in
                            state = value
                        }
                        .onEnded { value in
                            baseScale = min(max(baseScale * value, 1), 6)
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .updating($dragOffset) { value, state, _ in
                            state = value.translation
                        }
                        .onEnded { value in
                            baseOffset.width += value.translation.width
                            baseOffset.height += value.translation.height
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.spring()) {
                        baseScale = 1
                        baseOffset = .zero
                    }
                }

            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .foregroundColor(.white.opacity(0.9))
                            .padding(12)
                    }
                    Spacer()
                }
                Spacer()
            }
        }
    }
}
