import SwiftUI

struct ProjectListView: View {
    @EnvironmentObject private var store: ProjectStore
    @State private var isCreatingProject = false

    @State private var pendingDeletion: LyricalProject?

    var body: some View {
        List {
            if store.projects.isEmpty {
                ContentUnavailableView("No projects yet", systemImage: "music.mic")
            } else {
                Section("Projects") {
                    ForEach(store.projects) { project in
                        Button {
                            store.selectProject(project)
                        } label: {
                            ProjectRow(project: project)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                pendingDeletion = project
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isCreatingProject = true
                } label: {
                    Label("New Project", systemImage: "plus")
                }
            }
        }
        .alert("Delete project?", isPresented: Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        ), presenting: pendingDeletion) { project in
            Button("Delete", role: .destructive) { store.deleteProject(project) }
            Button("Cancel", role: .cancel) {}
        } message: { project in
            Text("“\(project.title)” and all of its takes will be removed from this iPhone.")
        }
        .sheet(isPresented: $isCreatingProject) {
            NavigationStack {
                ProjectSetupView {
                    isCreatingProject = false
                }
                .navigationTitle("New Project")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") {
                            isCreatingProject = false
                        }
                    }
                }
            }
        }
    }
}

struct ProjectRow: View {
    let project: LyricalProject

    var body: some View {
        let lines = project.activeSegments
        let completed = lines.filter { $0.starredTakeID != nil }.count
        VStack(alignment: .leading, spacing: 6) {
            Text(project.title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text("\(completed) of \(lines.count) clip lines starred")
                .font(.caption)
                .foregroundStyle(.secondary)
            ProgressView(value: Double(completed), total: Double(max(lines.count, 1)))
        }
        .padding(.vertical, 6)
    }
}
