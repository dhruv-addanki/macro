import SwiftUI

struct WorkoutView: View {
    var previousTab: () -> Void
    var nextTab: () -> Void
    @State private var store: WorkoutStore?
    @State private var openError: String?
    @State private var editor: Editor?

    private struct Editor: Identifiable {
        let id = UUID()
        var entry: WorkoutEntry? = nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 16) {
                        MacroHeader(previousLabel: "Previous tab", nextLabel: "Next tab", previous: previousTab, next: nextTab)
                        HStack(alignment: .center) {
                            Text("Workouts").font(MacroTypography.text(30, weight: .semibold, relativeTo: .title))
                                .accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 12)
                            Button { editor = Editor() } label: {
                                Image(systemName: "plus").font(.system(size: 18, weight: .semibold))
                                    .frame(width: 44, height: 44)
                                    .background(MacroTheme.accent.opacity(0.12), in: .circle)
                            }
                            .buttonStyle(.plain).foregroundStyle(MacroTheme.accent)
                            .accessibilityLabel("Log workout").accessibilityIdentifier("addWorkout")
                            .disabled(store == nil)
                        }
                    }
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)

                if let store {
                    if store.entries.isEmpty {
                        ContentUnavailableView("No workouts logged", systemImage: "dumbbell")
                            .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    } else {
                        Section {
                            ForEach(store.entries) { entry in
                                Button { editor = Editor(entry: entry) } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "dumbbell").foregroundStyle(MacroTheme.accent)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(entry.name).font(MacroTypography.text(16, weight: .medium))
                                            Text("\(entry.date.formatted(date: .abbreviated, time: .omitted)) · \(entry.minutes) min")
                                                .font(MacroTypography.text(13, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary)
                                        }
                                        Spacer(minLength: 8)
                                        Image("SettingsChevron").foregroundStyle(MacroTheme.muted)
                                    }.frame(minHeight: 52).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityIdentifier("workoutEntry")
                            }
                        } header: { SectionCaption(title: "History") }
                            .listRowBackground(MacroTheme.panel).listRowSeparatorTint(MacroTheme.separator)
                    }
                } else if let openError {
                    ErrorLabel(message: openError).listRowBackground(Color.clear)
                    Button("Retry", systemImage: "arrow.clockwise", action: openStore).listRowBackground(MacroTheme.panel)
                } else {
                    ProgressView().listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped).contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden).macroPage().toolbar(.hidden, for: .navigationBar)
            .task { if store == nil && openError == nil { openStore() } }
            .sheet(item: $editor) { item in
                if let store { WorkoutEditor(store: store, entry: item.entry) }
            }
        }
    }

    private func openStore() {
        do {
            store = try WorkoutStore(inMemory: ProcessInfo.processInfo.arguments.contains("--uitesting"))
            openError = nil
        } catch { openError = "Workout history could not open. \(error.localizedDescription)" }
    }
}

private struct WorkoutEditor: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let entry: WorkoutEntry?
    @State private var name: String
    @State private var date: Date
    @State private var duration: String
    @State private var confirmDelete = false
    @State private var error: String?

    init(store: WorkoutStore, entry: WorkoutEntry?) {
        self.store = store
        self.entry = entry
        _name = State(initialValue: entry?.name ?? "")
        _date = State(initialValue: entry?.date ?? .now)
        _duration = State(initialValue: String(entry?.minutes ?? 30))
    }

    private var minutes: Int? { Int(duration.trimmingCharacters(in: .whitespacesAndNewlines)) }
    private var valid: Bool {
        (1...120).contains(name.trimmingCharacters(in: .whitespacesAndNewlines).count)
            && minutes.map(WorkoutStore.durationRange.contains) == true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Workout name", text: $name).accessibilityIdentifier("workoutName")
                    DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                    LabeledContent("Duration (min)") {
                        TextField("Minutes", text: $duration).keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing).accessibilityIdentifier("workoutDuration")
                    }
                }.listRowBackground(MacroTheme.panel)
                if let error { ErrorLabel(message: error).listRowBackground(Color.clear) }
                if entry != nil {
                    Button("Delete workout", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        .listRowBackground(MacroTheme.panel)
                }
            }
            .macroForm()
            .navigationTitle(entry == nil ? "Log workout" : "Edit workout").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!valid).accessibilityIdentifier("saveWorkout")
                }
            }
            .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    guard let entry else { return }
                    do { try store.delete(entry); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
            }
        }
    }

    private func save() {
        guard let minutes else { return }
        do { try store.save(name: name, date: date, minutes: minutes, editing: entry); dismiss() }
        catch { self.error = error.localizedDescription }
    }
}
