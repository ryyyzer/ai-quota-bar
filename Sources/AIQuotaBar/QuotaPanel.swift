import AIQuotaCore
import AppKit
import SwiftUI

extension Provider {
    var title: String { self == .chatGPT ? "ChatGPT" : "Antigravity" }

    func icon(template: Bool = false) -> NSImage {
        let name = rawValue + (template ? "-template" : "")
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            image.isTemplate = template
            return image
        }
        return NSImage(systemSymbolName: self == .chatGPT ? "sparkle" : "sparkles",
                       accessibilityDescription: title) ?? NSImage()
    }
}

struct QuotaPanel: View {
    @ObservedObject var model: QuotaModel

    var body: some View {
        VStack(spacing: 9) {
            ForEach(model.snapshot.visibleProviders, id: \.self) { provider in
                QuotaCard(provider: provider, snapshot: model.snapshot[provider], refreshing: model.refreshing)
            }
            Divider().padding(.top, 2)
            if let error = model.loginError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            controls
        }
        .padding(12)
        .frame(width: 352)
    }

    private var controls: some View {
        HStack(spacing: 6) {
            Text("最近同步 \(QuotaFormatting.time(model.snapshot.lastSync))")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()
            Button(action: model.refresh) {
                Group {
                    if model.refreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .medium))
                    }
                }
                .frame(width: 26, height: 19)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(model.refreshing)
            .help("立即刷新")
            .accessibilityLabel("立即刷新")

            Toggle("开机自启", isOn: Binding(
                get: { model.launchesAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
        .font(.system(size: 10))
    }
}

private struct QuotaCard: View {
    let provider: Provider
    let snapshot: ProviderSnapshot
    let refreshing: Bool
    private let columnWidth: CGFloat = 104

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 5) {
                Image(nsImage: provider.icon())
                    .resizable()
                    .scaledToFit()
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
                Text(provider.title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .frame(width: 77)

            VStack(spacing: 6) {
                if let quota = snapshot.quota, !quota.isEmpty {
                    meters(quota)
                } else if snapshot.error == nil {
                    Text(refreshing ? "正在获取额度…" : "暂无额度")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let error = snapshot.error {
                    Label(error.message, systemImage: "exclamationmark.circle")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 85)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(.primary.opacity(0.09), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func meters(_ quota: Quota) -> some View {
        let weeklyOnly = provider == .chatGPT && quota.fiveHour == nil

        return HStack(spacing: 10) {
            Group {
                if weeklyOnly, let weekly = quota.weekly {
                    weeklyDetails(weekly, freeResetCount: quota.freeResetCount)
                } else if let fiveHour = quota.fiveHour {
                    WindowMeter(title: "5h剩余", window: fiveHour, provider: provider)
                } else {
                    Color.clear.frame(height: 0).accessibilityHidden(true)
                }
            }
            .frame(width: columnWidth)

            Group {
                if let weekly = quota.weekly {
                    if weeklyOnly {
                        QuotaRing(remainingPercent: weekly.remainingPercent)
                            .accessibilityLabel("周剩余 \(weekly.remainingPercent)%")
                    } else {
                        WindowMeter(title: "周剩余", window: weekly, provider: provider)
                    }
                } else {
                    Color.clear.frame(height: 0).accessibilityHidden(true)
                }
            }
            .frame(width: columnWidth)
        }
    }

    private func weeklyDetails(_ window: QuotaWindow, freeResetCount: Int?) -> some View {
        VStack(alignment: .center, spacing: 4) {
            Text("周剩余")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
            Text(QuotaFormatting.reset(window, for: provider))
            if let freeResetCount {
                Text("免费重置 \(freeResetCount)次")
            }
        }
        .font(.system(size: 10).monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

private struct WindowMeter: View {
    let title: String
    let window: QuotaWindow
    let provider: Provider

    var body: some View {
        VStack(spacing: 4) {
            QuotaRing(remainingPercent: window.remainingPercent)
            Text(title)
                .font(.system(size: 11, weight: .medium))
            Text(QuotaFormatting.reset(window, for: provider))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct QuotaRing: View {
    let remainingPercent: Int

    private var color: Color {
        switch remainingPercent {
        case 60...: .green
        case 20...: .orange
        default: .red
        }
    }

    var body: some View {
        ZStack {
            Circle().strokeBorder(color.opacity(0.18), lineWidth: 4)
            if remainingPercent > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(remainingPercent) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(2)
            }
            Text("\(remainingPercent)%")
                .font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
        }
        .frame(width: 49, height: 49)
    }
}
