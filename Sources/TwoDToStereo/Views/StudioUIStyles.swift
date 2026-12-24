import AppKit
import StereoStudioCore
import SwiftUI

/// ViewStereo 準拠のダークティント＋カラー枠線＋白文字ボタンスタイル
struct StereoTintedButtonStyle: ButtonStyle {
    let accent: Color
    var compact: Bool = false
    var fullWidth: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        StereoTintedButtonBody(
            configuration: configuration,
            accent: accent,
            compact: compact,
            fullWidth: fullWidth
        )
    }

    private struct StereoTintedButtonBody: View {
        let configuration: Configuration
        let accent: Color
        let compact: Bool
        let fullWidth: Bool

        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            let cornerRadius: CGFloat = compact ? 6 : 7
            configuration.label
                .foregroundStyle(isEnabled ? Color.white : Color.white.opacity(0.45))
                .padding(.horizontal, compact ? 9 : 12)
                .padding(.vertical, compact ? 4.5 : 6.5)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(accent.opacity(!isEnabled ? 0.08 : (configuration.isPressed ? 0.30 : (isHovered ? 0.24 : 0.18))))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(accent.opacity(!isEnabled ? 0.25 : (isHovered ? 0.95 : 0.78)), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .onHover { isHovered = $0 }
        }
    }
}

/// ViewStereo 準拠の高コントラスト・インスペクタ専用アクションボタンスタイル
struct InspectorActionButtonStyle: ButtonStyle {
    let accentColor: Color
    var isPending: Bool = false
    var fullWidth: Bool = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let activeColor = isPending ? Color.brightAmber : accentColor
        configuration.label
            .appSystemFont(size: 12, weight: .bold)
            .foregroundColor(
                isEnabled
                    ? (isPending ? Color.brightAmber : Color.white)
                    : Color.white.opacity(0.35)
            )
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, fullWidth ? 12 : 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        isEnabled
                            ? (configuration.isPressed
                                ? activeColor.opacity(0.28)
                                : (isPending ? activeColor.opacity(0.20) : activeColor.opacity(0.14)))
                            : Color.white.opacity(0.04)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(
                        isEnabled
                            ? (isPending ? activeColor : activeColor.opacity(0.85))
                            : Color.white.opacity(0.12),
                        lineWidth: isPending ? 1.5 : 1.0
                    )
            )
            .contentShape(Rectangle())
    }
}

/// ViewStereo 準拠の左カラーバー付きアコーディオン・セクションコンテナ
struct InspectorAccordionSection<Content: View>: View {
    let title: String
    let accentColor: Color
    let shortcutHint: String
    let summary: String?
    let borderColor: Color
    var hasPendingChanges: Bool = false
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(accentColor)
                    .frame(width: 4, height: 16)

                Text(LocalizedStringKey(title))
                    .appSystemFont(size: 12.5, weight: .bold)
                    .foregroundColor(.white)
                    .tracking(0.3)
                    .lineLimit(1)

                if hasPendingChanges {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(Color.brightAmber)
                            .frame(width: 6, height: 6)
                        Text(LocalizedStringKey("Pending"))
                            .appSystemFont(size: 9.5, weight: .bold)
                            .foregroundColor(Color.brightAmber)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.brightAmber.opacity(0.18), in: Capsule())
                }

                Spacer(minLength: 6)

                if let summary, !summary.isEmpty {
                    Text(summary)
                        .appSystemFont(size: 10.5, weight: .semibold, design: .monospaced)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(accentColor.opacity(0.14))

            Divider()
                .background(accentColor.opacity(0.28))

            content()
                .padding(12)
        }
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(borderColor, lineWidth: 1)
        )
    }
}

/// ViewStereo 準拠のステレオ視差予算（Percival 快適域）ゲージ
struct StereoDepthBudgetMeterView: View {
    let nearPercent: Double
    let farPercent: Double
    let hasWindowViolation: Bool
    let isAvailable: Bool
    var compact: Bool = false

    private var totalRangePct: Double {
        max(0.0, farPercent - nearPercent)
    }

    private var statusColor: Color {
        if !isAvailable { return .secondary }
        if hasWindowViolation || totalRangePct > 4.5 { return .palestineRed }
        if totalRangePct > 3.5 || nearPercent < -1.2 { return .brightAmber }
        return .brightTeal
    }

    private var statusLabel: String {
        if !isAvailable { return "—" }
        if hasWindowViolation { return String(localized: "Window Violation") }
        if totalRangePct > 4.5 { return String(localized: "Excessive Depth") }
        if totalRangePct > 3.5 { return String(localized: "Deep Comfort") }
        return String(localized: "Percival Comfort")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
                Text(LocalizedStringKey("Stereo Depth Budget"))
                    .appSystemFont(size: 10.5, weight: .semibold)
                    .foregroundColor(.secondary)
                Spacer()
                Text(statusLabel)
                    .appSystemFont(size: 10, weight: .bold)
                    .foregroundColor(statusColor)
            }

            GeometryReader { geo in
                let w = geo.size.width
                let ratio = isAvailable ? min(1.0, max(0.0, totalRangePct / 5.0)) : 0.0
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.white.opacity(0.08))
                    // 快適域上限（4.0%）のガイドライン
                    Rectangle()
                        .fill(Color.white.opacity(0.28))
                        .frame(width: 1)
                        .offset(x: w * 0.80)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(statusColor)
                        .frame(width: w * CGFloat(ratio))
                }
            }
            .frame(height: 6)

            HStack {
                Text(isAvailable ? String(format: "Near: %+.2f%%", nearPercent) : "Near: —")
                Spacer()
                Text(isAvailable ? String(format: "Range: %.2f%%", totalRangePct) : "Range: —")
                    .foregroundColor(statusColor)
                Spacer()
                Text(isAvailable ? String(format: "Far: %+.2f%%", farPercent) : "Far: —")
            }
            .appSystemFont(size: 9.5, weight: .medium, design: .monospaced)
            .foregroundColor(.secondary)
        }
        .padding(8)
        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(statusColor.opacity(0.32), lineWidth: 0.8)
        )
    }
}

/// ViewStereo 準拠の統一プログレスカード（中央モーダル / 下部フローティング共用）
struct StudioProgressCardView: View {
    let title: String
    let subtitle: String?
    let progressValue: Double?
    let detailLeft: String?
    let detailRight: String?
    let accent: Color
    let isCompact: Bool
    let onCancel: (() -> Void)?

    var body: some View {
        VStack(spacing: isCompact ? 10 : 14) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(isCompact ? .small : .regular)
                Text(title)
                    .appSystemFont(size: isCompact ? 13 : 15, weight: .bold)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .appSystemFont(size: 12)
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }

            if let progressValue {
                ProgressView(value: min(1.0, max(0.0, progressValue)), total: 1.0)
                    .tint(accent)
                    .frame(maxWidth: isCompact ? 380 : 340)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(accent)
                    .frame(maxWidth: isCompact ? 380 : 340)
            }

            if (detailLeft != nil && !(detailLeft?.isEmpty ?? true)) || (detailRight != nil && !(detailRight?.isEmpty ?? true)) {
                HStack {
                    if let detailLeft, !detailLeft.isEmpty {
                        Text(detailLeft)
                            .appSystemFont(size: 11, weight: .medium)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    if let detailRight, !detailRight.isEmpty {
                        Text(detailRight)
                            .appSystemFont(size: 11.5, weight: .bold, design: .monospaced)
                            .foregroundColor(accent)
                    }
                }
                .frame(maxWidth: isCompact ? 380 : 340)
            }

            if let onCancel {
                Button(role: .destructive) {
                    onCancel()
                } label: {
                    Text("中断")
                        .appSystemFont(size: 12, weight: .semibold)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .padding(.top, 2)
            }
        }
        .padding(isCompact ? 16 : 24)
        .frame(width: 420)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: isCompact ? 14 : 16))
        .overlay(
            RoundedRectangle(cornerRadius: isCompact ? 14 : 16)
                .stroke(accent.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(isCompact ? 0.45 : 0.6), radius: isCompact ? 16 : 24, x: 0, y: isCompact ? 6 : 10)
    }
}

/// ViewStereo 準拠のセクションヘッダー
struct StudioSectionHeader: View {
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color)
                .frame(width: 3, height: 13)
            Text(LocalizedStringKey(title))
                .appSystemFont(size: 11, weight: .bold)
                .foregroundColor(color)
                .tracking(0.6)
        }
    }
}

/// ViewStereo 準拠のテレメトリ行
struct StudioTelemetryRow: View {
    let label: String
    let value: String
    var highlight: Color = .primary

    var body: some View {
        HStack {
            Text(LocalizedStringKey(label))
                .appSystemFont(size: 11.5)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .appSystemFont(size: 11.5, weight: .semibold, design: .monospaced)
                .foregroundColor(highlight)
        }
    }
}
