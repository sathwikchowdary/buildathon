// StorageSummaryHeader.swift
// Dashboard header card: total library size, estimated reclaimable space, and
// asset count, with a small reclaimable-fraction bar.

import SwiftUI

struct StorageSummaryHeader: View {
    private let totalBytes: Int64
    private let reclaimableBytes: Int64
    private let assetCount: Int

    init(totalBytes: Int64, reclaimableBytes: Int64, assetCount: Int) {
        self.totalBytes = totalBytes
        self.reclaimableBytes = reclaimableBytes
        self.assetCount = assetCount
    }

    private var reclaimableFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, Double(reclaimableBytes) / Double(totalBytes))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Photo Library")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(formattedBytes(totalBytes))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .contentTransition(.numericText())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(assetCount)")
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .contentTransition(.numericText())
                    Text(assetCount == 1 ? "item" : "items")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.quaternary)
                        if reclaimableFraction > 0 {
                            Capsule()
                                .fill(.orange.gradient)
                                .frame(width: max(6, proxy.size.width * reclaimableFraction))
                        }
                    }
                }
                .frame(height: 10)

                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.orange)
                    Text("\(formattedBytes(reclaimableBytes)) estimated reclaimable")
                        .foregroundStyle(.secondary)
                }
                .font(.footnote)
            }
        }
        .padding(18)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Library uses \(formattedBytes(totalBytes)) across \(assetCount) items. " +
            "About \(formattedBytes(reclaimableBytes)) is reclaimable."
        )
    }
}

#Preview {
    StorageSummaryHeader(totalBytes: 58_000_000_000, reclaimableBytes: 12_400_000_000, assetCount: 24_312)
        .padding()
}
