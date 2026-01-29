import SwiftUI
import SwiftData
import Foundation

@main
struct NovaOSApp: App {
    let container: ModelContainer

    init() {
        // SwiftData can fail to load if the on-device store becomes incompatible after schema changes.
        // We recover by recreating the store once, instead of crashing.
        container = Self.makeModelContainerWithRecovery()

        NovaSeeder.seedIfNeeded(context: container.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .modelContainer(container)
        }
    }
}

extension NovaOSApp {
    static func makeModelContainerWithRecovery() -> ModelContainer {
        let schema = Schema([
            NovaAccount.self,
            NovaTrade.self,
            NovaTradePlan.self,
            NovaChallenge.self
        ])

        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        // Ensure directory exists when using an explicit URL.
        try? fm.createDirectory(at: appSupport, withIntermediateDirectories: true)

        let storeURL = appSupport.appendingPathComponent("NovaOS.store")
        let config = ModelConfiguration("NovaOS", schema: schema, url: storeURL)

        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // Attempt a one-time recovery: delete the persistent store and retry.
            // (This resolves corruption or incompatible schema issues.)
            try? fm.removeItem(at: storeURL)
            try? fm.removeItem(at: URL(fileURLWithPath: storeURL.path + "-wal"))
            try? fm.removeItem(at: URL(fileURLWithPath: storeURL.path + "-shm"))

            do {
                return try ModelContainer(for: schema, configurations: [config])
            } catch {
                // If this still fails, crash with a clear message.
                fatalError("SwiftData container failed: \(error)")
            }
        }
    }
}

enum NovaSeeder {
    static func seedIfNeeded(context: ModelContext) {
        let fd = FetchDescriptor<NovaAccount>()
        let count = (try? context.fetchCount(fd)) ?? 0
        guard count == 0 else { return }

        let main = NovaAccount(name: "Main", startingBalance: 5000, dailyGoalRate: 0.05)
        context.insert(main)

        let ch = NovaChallenge(
            accountId: main.id,
            title: "Path to 1M",
            targetBalance: 1_000_000,
            dailyRate: 0.05,
            isActive: true
        )
        context.insert(ch)

        do { try context.save() } catch { print("Seed save error: \(error)") }
    }
}
