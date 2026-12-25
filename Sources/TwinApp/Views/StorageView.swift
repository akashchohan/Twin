import SwiftUI
import TwinCore

struct StorageView: View {
    @Bindable var viewModel: TwinViewModel
    @State private var isConfirmingCleanup = false

    private var twinsBySize: [TwinRecord] {
        viewModel.twins.sorted { ($0.cachedDiskSizeBytes ?? 0) > ($1.cachedDiskSizeBytes ?? 0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                memorySection
                storageSection
                leftoversSection
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Memory & Storage")
        .task {
            viewModel.scanOrphans()
            await viewModel.refreshDiskSizes()
        }
        .confirmationDialog(
            "Delete \(viewModel.orphanItems.count) leftover item\(viewModel.orphanItems.count == 1 ? "" : "s")?",
            isPresented: $isConfirmingCleanup
        ) {
            Button("Delete", role: .destructive) { viewModel.cleanupOrphans() }
        } message: {
            Text("They belong to twins that are no longer in your list. This cannot be undone.")
        }
    }

    private var memorySection: some View {
        section("Memory", total: viewModel.totalMemoryBytes) {
            if !viewModel.runningTwinIDs.isEmpty {
                Button("Quit All") { viewModel.quitAll() }
                    .glassButton()
                    .controlSize(.small)
            }
        } content: {
            if viewModel.runningTwins.isEmpty {
                note("No twins are running, so they are using no memory.")
            }
            ForEach(viewModel.runningTwins) { twin in
                let bytes = viewModel.memoryByTwin[twin.id] ?? 0
                usageRow(twin, bytes: bytes, of: viewModel.totalMemoryBytes) {
                    Button("Quit") { viewModel.quit(twin) }
                }
            }
            Divider()
            Picker("Quit twins I’m not using", selection: $viewModel.settings.sleepAfterMinutes) {
                Text("Never").tag(0)
                Text("After 15 minutes").tag(15)
                Text("After 30 minutes").tag(30)
                Text("After 1 hour").tag(60)
                Text("After 3 hours").tag(180)
            }
            .fixedSize()
            .onChange(of: viewModel.settings.sleepAfterMinutes) { viewModel.saveSettings() }
            note("A twin that has quit cannot show notifications. Your sign-in and data are kept.")
        }
    }

    private var storageSection: some View {
        section("Storage", total: viewModel.totalDiskBytes) {
            EmptyView()
        } content: {
            if viewModel.twins.isEmpty { note("You have no twins yet.") }
            ForEach(twinsBySize) { twin in
                usageRow(twin, bytes: twin.cachedDiskSizeBytes ?? 0, of: viewModel.totalDiskBytes) {
                    Button("Delete…") { viewModel.requestUninstall(twin) }
                }
            }
            if viewModel.twins.contains(where: { $0.mode == .nativeClone }) {
                note("Copies share their files with the original app, so the real space used is lower than shown.")
            }
        }
    }

    private var leftoversSection: some View {
        section("Leftovers", total: viewModel.orphanItems.reduce(0) { $0 + $1.sizeBytes }) {
            if !viewModel.orphanItems.isEmpty {
                Button("Delete All…") { isConfirmingCleanup = true }
                    .glassButton()
                    .controlSize(.small)
            }
        } content: {
            if viewModel.orphanItems.isEmpty { note("Nothing left behind by deleted twins.") }
            ForEach(viewModel.orphanItems) { item in
                HStack {
                    Text(URL(fileURLWithPath: item.path).lastPathComponent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(TwinStore.formattedBytes(item.sizeBytes))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 12.5))
                .help(item.path)
            }
        }
    }

    private func section<Accessory: View, Content: View>(
        _ title: String, total: Int64,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 15, weight: .semibold))
                if total > 0 {
                    Text(TwinStore.formattedBytes(total))
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .animation(.default, value: total)
                }
                Spacer()
                accessory()
            }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(radius: 22)
    }

    private func usageRow<Action: View>(_ twin: TwinRecord, bytes: Int64, of total: Int64, @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 12) {
            AppIcon(image: viewModel.icon(for: twin), size: 30)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(twin.displayName).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Spacer()
                    Text(TwinStore.formattedBytes(bytes))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                GeometryReader { proxy in
                    Capsule().fill(.primary.opacity(0.08))
                    Capsule().fill(.tint)
                        .frame(width: total > 0 ? max(4, proxy.size.width * Double(bytes) / Double(total)) : 0)
                        .animation(.smooth(duration: 0.5), value: bytes)
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
            action().controlSize(.small)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
