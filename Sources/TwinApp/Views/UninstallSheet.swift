import SwiftUI
import TwinCore

struct UninstallSheet: View {
    @Environment(\.dismiss) private var dismiss
    let viewModel: TwinViewModel
    let plan: UninstallPlan

    @State private var isDeleting = false

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                AppIcon(image: viewModel.icon(for: plan.twin), size: 72)
                    .scaleEffect(isDeleting ? 0.6 : 1)
                    .opacity(isDeleting ? 0.25 : 1)
                    .blur(radius: isDeleting ? 6 : 0)
                    .animation(.smooth(duration: 0.8), value: isDeleting)
                Text("Delete “\(plan.twin.displayName)”?")
                    .font(.system(size: 18, weight: .bold))
                Text("This permanently deletes the twin and signs it out. It cannot be undone.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(plan.items.filter(\.exists)) { item in
                    HStack {
                        Text(item.label)
                        Spacer()
                        Text(TwinStore.formattedBytes(item.sizeBytes))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .help(item.path)
                }
                if plan.removesWebKitDataStore {
                    Text("Website cookies and saved data")
                }
                Divider()
                HStack {
                    Text("Total").fontWeight(.semibold)
                    Spacer()
                    Text(TwinStore.formattedBytes(plan.totalSizeBytes)).fontWeight(.semibold).monospacedDigit()
                }
            }
            .font(.system(size: 12.5))
            .padding(16)
            .glassSurface(radius: 18)

            Label("\(plan.twin.originalAppName) and your own files stay as they are.", systemImage: "checkmark.shield.fill")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button { dismiss() } label: { Text("Cancel").frame(maxWidth: .infinity) }
                    .glassButton()
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive) {
                    isDeleting = true
                    Task {
                        await viewModel.confirmUninstall(plan: plan)
                        isDeleting = false
                    }
                } label: {
                    Text(isDeleting ? "Deleting…" : "Delete").frame(maxWidth: .infinity)
                }
                .glassButton(prominent: true)
                .tint(.red)
            }
            .controlSize(.large)
            .disabled(isDeleting)
        }
        .padding(26)
        .frame(width: 400)
        .background(ThemeBackdrop(phase: 2))
        .interactiveDismissDisabled(isDeleting)
    }
}
