import AIQuotaCore
import SwiftUI

@MainActor
final class QuotaModel: ObservableObject {
    @Published private(set) var snapshot = QuotaCache.load()
    @Published private(set) var refreshing = false
    @Published private(set) var launchesAtLogin = LaunchAtLogin.isEnabled
    @Published private(set) var loginError: String?

    var statusChanged: (() -> Void)?
    private(set) var refreshTask: Task<Void, Never>?

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        refreshTask = Task {
            await withTaskGroup(of: (Provider, Result<Quota, CollectionError>).self) { group in
                for provider in Provider.allCases {
                    group.addTask { (provider, await QuotaCollector.collect(provider)) }
                }
                for await (provider, result) in group {
                    snapshot.apply(result, to: provider)
                    statusChanged?()
                }
            }
            do {
                try QuotaCache.save(snapshot)
            } catch {
                NSLog("AIQuotaBar: 无法写入额度缓存")
            }
            refreshing = false
            refreshTask = nil
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.setEnabled(enabled)
            launchesAtLogin = LaunchAtLogin.isEnabled
            loginError = nil
        } catch {
            loginError = "无法更新开机自启"
        }
    }
}
