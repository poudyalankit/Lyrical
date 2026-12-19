import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ProjectStore

    var body: some View {
        NavigationStack {
            Group {
                if let project = store.project {
                    ProjectWorkspaceView(project: project)
                } else {
                    ProjectListView()
                }
            }
            .navigationTitle("Lyrical")
            .alert("Lyrical", isPresented: Binding(get: {
                store.errorMessage != nil
            }, set: { _ in
                store.errorMessage = nil
            })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.errorMessage ?? "")
            }
        }
    }
}
