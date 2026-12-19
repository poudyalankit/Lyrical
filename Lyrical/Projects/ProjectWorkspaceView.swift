import SwiftUI

struct ProjectWorkspaceView: View {
    @EnvironmentObject private var store: ProjectStore
    @StateObject private var exporter = ExportCoordinator()
    let project: LyricalProject

    var body: some View {
        let currentProject = store.project ?? project
        DashboardView(project: currentProject)
            .navigationTitle(currentProject.title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        store.closeProject()
                    } label: {
                        Label("Projects", systemImage: "chevron.left")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task {
                                await exporter.export(project: currentProject, takeURL: store.takeURL(for:))
                            }
                        } label: {
                            Label("Cut Video", systemImage: "scissors")
                        }

                        Button {
                            Task {
                                await exporter.exportUncut(project: currentProject, takeURL: store.takeURL(for:))
                            }
                        } label: {
                            Label("Uncut Takes", systemImage: "film")
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .disabled(currentProject.completedCount == 0 || exporter.isExporting)
                }
            }
            .alert("Export", isPresented: Binding(get: {
                exporter.message != nil
            }, set: { _ in
                exporter.message = nil
            })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exporter.message ?? "")
            }
            .sheet(item: Binding(get: {
                exporter.exportedURL.map(ShareURL.init(url:))
            }, set: { _ in
                exporter.exportedURL = nil
            })) { shareURL in
                ShareSheet(items: [shareURL.url])
            }
    }
}
struct DashboardView: View {
    @EnvironmentObject private var store: ProjectStore
    let project: LyricalProject

    var body: some View {
        let currentProject = store.project ?? project
        let lines = currentProject.activeSegments
        let completed = lines.filter { $0.starredTakeID != nil }.count
        List {
            Section {
                ProgressView(value: Double(completed), total: Double(max(1, lines.count))) {
                    Text("\(completed) of \(lines.count) clip lines starred")
                }
                .padding(.vertical, 8)
            }

            Section {
                NavigationLink {
                    ProjectTimelineView(project: currentProject)
                } label: {
                    Label("Edit Timeline", systemImage: "slider.horizontal.3")
                }
            }

            Section("Segments") {
                ForEach(lines) { segment in
                    NavigationLink {
                        SegmentDetailView(segment: segment)
                    } label: {
                        SegmentRow(segment: segment)
                    }
                }
            }
        }
    }
}
