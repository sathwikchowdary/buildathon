// FreedSpaceCelebrationView.swift
// Full-screen celebration after a deletion: confetti, a count-up of the bytes
// freed, and the Recently Deleted recovery reassurance.

import SwiftUI

struct FreedSpaceCelebrationView: View {
    private let bytesFreed: Int64
    private let onDismiss: () -> Void

    @State private var appearDate: Date?
    @State private var particles = ConfettiParticle.make(count: 90)

    init(bytesFreed: Int64, onDismiss: @escaping () -> Void) {
        self.bytesFreed = bytesFreed
        self.onDismiss = onDismiss
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let elapsed = appearDate.map { timeline.date.timeIntervalSince($0) } ?? 0

            ZStack {
                Color(.systemBackground)
                    .ignoresSafeArea()

                confetti(elapsed: elapsed)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                VStack(spacing: 18) {
                    Spacer()

                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 74))
                        .foregroundStyle(.green.gradient)
                        .symbolEffect(.bounce, options: .repeat(2), value: appearDate)

                    Text("Space Reclaimed!")
                        .font(.title2.weight(.semibold))

                    Text(formattedBytes(countedUpBytes(elapsed: elapsed)))
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .accessibilityLabel("Freed \(formattedBytes(bytesFreed))")

                    Text("Photos moved to Recently Deleted — recoverable for 30 days.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)

                    Spacer()

                    Button {
                        onDismiss()
                    } label: {
                        Text("Done")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 32)
                    .padding(.bottom, 28)
                }
            }
        }
        .onAppear {
            appearDate = .now
            Haptics.success()
        }
    }

    /// Eased count-up over the first 1.2 seconds.
    private func countedUpBytes(elapsed: TimeInterval) -> Int64 {
        let progress = min(1, max(0, elapsed / 1.2))
        let eased = 1 - pow(1 - progress, 3)
        return Int64(Double(bytesFreed) * eased)
    }

    // MARK: Confetti

    private func confetti(elapsed: TimeInterval) -> some View {
        Canvas { context, size in
            guard elapsed < 4.5 else { return }
            for particle in particles {
                let t = elapsed - particle.delay
                guard t > 0 else { continue }

                let x = particle.startX * size.width + particle.drift * t * 60
                let y = -20 + particle.speed * t * (size.height * 0.35)
                guard y < size.height + 30 else { continue }

                let opacity = elapsed > 3.5 ? max(0, 1 - (elapsed - 3.5)) : 1
                let rect = CGRect(x: 0, y: 0, width: particle.size, height: particle.size * 0.6)

                var piece = context
                piece.translateBy(x: x, y: y)
                piece.rotate(by: .radians(particle.spin * t))
                piece.opacity = opacity
                piece.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(particle.color))
            }
        }
    }
}

/// One confetti piece with fixed random attributes; motion derives purely from time.
private struct ConfettiParticle {
    let startX: Double     // 0...1 fraction of screen width
    let delay: Double
    let speed: Double
    let drift: Double
    let spin: Double
    let size: Double
    let color: Color

    static let palette: [Color] = [.red, .orange, .yellow, .green, .mint, .blue, .purple, .pink]

    static func make(count: Int) -> [ConfettiParticle] {
        (0..<count).map { index in
            ConfettiParticle(
                startX: .random(in: 0...1),
                delay: .random(in: 0...1.2),
                speed: .random(in: 0.9...2.2),
                drift: .random(in: -0.8...0.8),
                spin: .random(in: -6...6),
                size: .random(in: 6...12),
                color: palette[index % palette.count]
            )
        }
    }
}

#Preview {
    FreedSpaceCelebrationView(bytesFreed: 3_200_000_000) {}
}
