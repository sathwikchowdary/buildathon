// MonthlyReportView.swift
// Monthly usage report: used vs untouched photos this month, a six-month trend
// chart, and a callout for the space that's ready to clean.

import SwiftUI
import Charts

struct MonthlyReportView: View {
    @Environment(LibraryModel.self) private var library
    @State private var report: MonthlyReportData?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let report {
                    headlineCard(report)
                    trendChart(report)
                    cleanupCallout(report)

                    if report.currentMonthUsed == 0 {
                        Label(
                            "Usage tracking builds up as you view, share, and export photos with PhotoPulse.",
                            systemImage: "info.circle"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text("Enable the monthly cleanup reminder in Settings → Notifications.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ProgressView()
                        .controlSize(.large)
                        .padding(.top, 120)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Monthly Report")
        .task {
            report = library.monthlyReport()
        }
        .refreshable {
            report = library.monthlyReport()
        }
        .onChange(of: library.isScanning) { _, scanning in
            if !scanning {
                report = library.monthlyReport()
            }
        }
    }

    // MARK: Headline

    private func headlineCard(_ report: MonthlyReportData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("This Month")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 0) {
                statColumn(
                    value: report.currentMonthUsed,
                    label: "photos used",
                    color: .green,
                    systemImage: "hand.tap.fill"
                )
                Divider()
                    .padding(.horizontal, 12)
                statColumn(
                    value: report.currentMonthUntouched,
                    label: "went untouched",
                    color: .orange,
                    systemImage: "moon.zzz.fill"
                )
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "This month you used \(report.currentMonthUsed) photos, " +
            "\(report.currentMonthUntouched) went untouched."
        )
    }

    private func statColumn(value: Int, label: String, color: Color, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: systemImage)
                .font(.subheadline)
                .foregroundStyle(color)
            Text("\(value)")
                .font(.system(.title, design: .rounded, weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Chart

    private func trendChart(_ report: MonthlyReportData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Used vs. Untouched")
                .font(.headline)

            Chart {
                ForEach(report.monthlyStats) { stat in
                    BarMark(
                        x: .value("Month", stat.monthStart, unit: .month),
                        y: .value("Photos", stat.usedCount)
                    )
                    .foregroundStyle(by: .value("Status", "Used"))
                    .position(by: .value("Status", "Used"))

                    BarMark(
                        x: .value("Month", stat.monthStart, unit: .month),
                        y: .value("Photos", stat.untouchedCount)
                    )
                    .foregroundStyle(by: .value("Status", "Untouched"))
                    .position(by: .value("Status", "Untouched"))
                }
            }
            .chartForegroundStyleScale([
                "Used": Color.green,
                "Untouched": Color.orange,
            ])
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .chartLegend(position: .top, alignment: .leading)
            .frame(height: 220)
            .accessibilityLabel("Bar chart of used versus untouched photos over the last six months")
        }
        .padding(18)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: Cleanup callout

    private func cleanupCallout(_ report: MonthlyReportData) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.orange.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("\(formattedBytes(report.unusedBytes)) ready to clean")
                    .font(.headline)
                Text("Head to the Dashboard to review and delete unused photos.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
