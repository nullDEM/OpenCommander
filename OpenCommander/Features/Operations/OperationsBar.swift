import SwiftUI
import AppKit
import OpenCommanderCore

/// Zwijany obszar kolejki operacji. Postęp jest liczony w elementach, nie w bajtach.
struct OperationsBar: View {
    let state: AppState
    @Environment(\.glass) private var glass
    @State private var listHeight: CGFloat = 0

    var body: some View {
        let ops = state.operations
        if let activity = state.archiveActivity {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(activity).font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, glass ? 7 : 4)
            .floatingBar(cornerRadius: 14)
        }
        if !ops.jobs.isEmpty {
            VStack(spacing: 0) {
                if !glass { Divider() }
                HStack {
                    Button {
                        withAnimation(Motion.standard) { state.operationsExpanded.toggle() }
                    } label: {
                        Label("Operacje (\(ops.jobs.count))", systemImage: state.operationsExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(state.operationsExpanded ? "Zwiń operacje" : "Rozwiń operacje")
                    Spacer()
                    if ops.jobs.contains(where: { $0.state.isFinished }) {
                        Button("Wyczyść zakończone") { ops.clearFinished() }.font(.caption).buttonStyle(.link)
                    }
                }
                .padding(.horizontal, glass ? 14 : 10).padding(.vertical, glass ? 7 : 4)

                if state.operationsExpanded {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(ops.jobs.reversed()) { job in
                                // `.equatable()`: kolejny tik postępu jednego zadania nie przerysowuje pozostałych (np. zakończonych z listą błędów).
                                JobRow(job: job, ops: ops).equatable()
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                                    .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                        .padding(.horizontal, 10).padding(.bottom, 8)
                        .animation(Motion.standard, value: ops.jobs.map(\.id))
                        .background(GeometryReader { Color.clear.preference(key: ContentHeightKey.self, value: $0.size.height) })
                    }
                    // Tyle miejsca, ile zajmują zadania (do 190 pt), zamiast stałej, w większości pustej wysokości.
                    .frame(height: listHeight > 0 ? min(listHeight, 190) : 190)
                    .onPreferenceChange(ContentHeightKey.self) { listHeight = $0 }
                }
            }
            .floatingBar(cornerRadius: 18)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
