import PatchMgrKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: UpdatesViewModel
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let errorMessage = model.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            updateList
            actionBar
            if let job = model.snapshot?.job, job.isRunning || (!job.message.isEmpty && job.message != "Idle") {
                Text(job.message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 420)
        .task { model.start() }
        .onAppear { model.acknowledgeWindowPresented() }
        .onChange(of: model.shouldCloseWindow) { _, shouldClose in
            guard shouldClose else { return }
            dismissWindow(id: PatchMgrWindowID.updates)
            model.acknowledgeWindowPresented()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Pending updates")
                .font(.largeTitle.weight(.semibold))
            Text("Choose which managed updates to apply. You can defer within the allowed window.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var updateList: some View {
        if let updates = model.snapshot?.updates, !updates.isEmpty {
            List(updates) { update in
                HStack(alignment: .top, spacing: 12) {
                    Toggle("", isOn: Binding(
                        get: { model.selectedIDs.contains(update.id) },
                        set: { _ in model.toggle(update.id) }
                    ))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(update.title)
                            .font(.headline)
                        Text("Version \(update.version) · \(byteCount(update.byteSize))")
                            .foregroundStyle(.secondary)
                        Text("Deadline \(update.deadline.formatted(date: .abbreviated, time: .shortened)) · \(update.deferralsRemaining) deferrals left")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if update.requiresRestart {
                            Text("Restart required after install")
                                .font(.footnote)
                        }
                        if let lastError = update.lastError {
                            Text(lastError)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            .listStyle(.inset)
        } else {
            ContentUnavailableView(
                "No pending updates",
                systemImage: "checkmark.circle",
                description: Text("When management drops packages into the waiting folder, they will appear here.")
            )
        }
    }

    private var actionBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button("Defer") {
                    Task { await model.deferSelected() }
                }
                .buttonStyle(.glass)
                .disabled(model.selectedIDs.isEmpty || model.isBusy)

                Spacer()

                Button("Install Selected") {
                    Task { await model.installSelected() }
                }
                .buttonStyle(.glass)
                .disabled(model.selectedIDs.isEmpty || model.isBusy)

                if model.snapshot?.allowInstallAll != false {
                    Button("Install All") {
                        Task { await model.installAll() }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled((model.snapshot?.updates.isEmpty ?? true) || model.isBusy)
                }
            }
        }
    }

    private func byteCount(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}

#Preview("Pending updates") {
    ContentView(model: UpdatesViewModel(preview: .preview))
}

#Preview("No daemon") {
    ContentView(model: UpdatesViewModel())
}
