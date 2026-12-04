import SwiftUI
import UIKit

public struct DiagnosticLogView: View {
    @EnvironmentObject var logger: DiagnosticLogger

    @State private var selectedCategory: DiagnosticCategory? = nil
    @State private var copiedBanner: Bool = false

    private var filteredEntries: [DiagnosticLogEntry] {
        let reversed = logger.entries.reversed()
        guard let cat = selectedCategory else {
            return Array(reversed)
        }
        return reversed.filter { $0.category == cat }
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Filter Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "All (\(logger.entries.count))", isSelected: selectedCategory == nil) {
                        selectedCategory = nil
                    }
                    ForEach(DiagnosticCategory.allCases) { cat in
                        let count = logger.entries.filter { $0.category == cat }.count
                        filterChip(title: "\(cat.rawValue) (\(count))", isSelected: selectedCategory == cat) {
                            selectedCategory = cat
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
            }
            .background(Color.white.opacity(0.04))

            if copiedBanner {
                Text("Copied logs to clipboard")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.green)
                    .padding(.vertical, 6)
            }

            if filteredEntries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 38))
                        .foregroundColor(.secondary)
                    Text("No logs in this category")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredEntries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(entry.category.rawValue)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(badgeColor(for: entry.category))
                                .cornerRadius(4)

                            Text(DiagnosticLogger.formatTime(entry.timestamp))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                        }

                        Text(entry.message)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.primary)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.plain)
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: 80)
                }
            }
        }
        .navigationTitle("Diagnostic Logs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button(action: {
                    UIPasteboard.general.string = logger.formattedExportText()
                    copiedBanner = true
                    Task {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        copiedBanner = false
                    }
                }) {
                    Image(systemName: "doc.on.doc")
                }

                Button(action: {
                    logger.clear()
                }) {
                    Image(systemName: "trash")
                }
            }
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isSelected ? Color.pink : Color.white.opacity(0.1))
                .foregroundColor(.white)
                .clipShape(Capsule())
        }
    }

    private func badgeColor(for category: DiagnosticCategory) -> Color {
        switch category {
        case .error: return .red
        case .jukebox: return .green
        case .network: return .cyan
        case .cache: return .blue
        case .lyrics: return .purple
        case .scrobble: return .orange
        case .info: return .gray
        }
    }
}
