// ScoreBadge.swift
// Small capsule badge showing an asset's cleanup score (or a shield when protected),
// colored by its cleanup bucket.

import SwiftUI

struct ScoreBadge: View {
    private let asset: ScoredAsset

    init(asset: ScoredAsset) {
        self.asset = asset
    }

    var body: some View {
        Group {
            if asset.isProtected {
                Image(systemName: "shield.fill")
            } else {
                Text("\(asset.score)")
                    .monospacedDigit()
            }
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(bucketColor, in: Capsule())
        .accessibilityLabel(accessibilityText)
    }

    /// Saturated bucket colors keep white glyphs readable in light and dark mode.
    private var bucketColor: Color {
        switch asset.bucket {
        case .safeToDelete: .red
        case .probablyUnused: .orange
        case .inUse: .green
        }
    }

    private var accessibilityText: String {
        asset.isProtected ? "Protected" : "Cleanup score \(asset.score) out of 100"
    }
}
