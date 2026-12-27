import SwiftUI
import SmallibreCore

struct LibraryFilterBar: View {
    @Bindable var model: AppModel
    @State private var showingFilters = false
    private var active: Bool { model.currentQuery.readState != .any || !model.tagFilter.isEmpty || !model.seriesFilter.isEmpty }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { showingFilters.toggle() } label: {
                    Label(L(active ? "Filtered" : "Filters"), systemImage: "line.3.horizontal.decrease.circle")
                }
                .buttonStyle(.control(height: 26))
                .popover(isPresented: $showingFilters) { filters }
                if active {
                    Button(L("Clear")) {
                        if model.filter == "read" || model.filter == "unread" { model.filter = "all" }
                        model.clearOrganizationFilters()
                    }.buttonStyle(.plain).foregroundStyle(SmallibreTheme.text2)
                }
                Button(L("Save View…")) { model.namingFilter = true }
                    .buttonStyle(.control(height: 26)).disabled(model.store == nil)
                Spacer(minLength: 4)
                Text(model.visibleBooks.count == 1 ? L("%d book", model.visibleBooks.count) : L("%d books", model.visibleBooks.count)).foregroundStyle(SmallibreTheme.text3).lineLimit(1)
                Button { model.libraryList.toggle() } label: {
                    Image(systemName: model.libraryList ? "square.grid.2x2" : "list.bullet")
                }.buttonStyle(.control(height: 26))
                    .help(model.libraryList ? L("Show covers") : L("Show list"))
                    .accessibilityLabel(model.libraryList ? L("Show covers") : L("Show list"))
            }
            .font(.system(size: 12)).padding(.horizontal, 20).padding(.vertical, 8)
            Hairline()
        }
    }
    private var filters: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Filter books")).font(.headline)
            Picker(L("Reading"), selection: Binding(get: { model.currentQuery.readState }, set: {
                if model.filter == "read" || model.filter == "unread" { model.filter = "all" }
                model.readState = $0
            })) {
                Text(L("Any")).tag(LibraryQuery.ReadState.any)
                Text(L("Unread")).tag(LibraryQuery.ReadState.unread)
                Text(L("Read")).tag(LibraryQuery.ReadState.read)
            }
            Picker(L("Tag"), selection: $model.tagFilter) {
                Text(L("Any tag")).tag("")
                ForEach(Array(Set(model.allTags + [model.tagFilter])).filter { !$0.isEmpty }.sorted(), id: \.self) { Text($0).tag($0) }
            }
            Picker(L("Series"), selection: $model.seriesFilter) {
                Text(L("Any series")).tag("")
                ForEach(Array(Set(model.allSeries + [model.seriesFilter])).filter { !$0.isEmpty }.sorted(), id: \.self) { Text($0).tag($0) }
            }
            Text(L("Combine these with search and the selected format."))
                .font(.system(size: 12)).foregroundStyle(SmallibreTheme.text3)
            HStack { Spacer(); Button(L("Done")) { showingFilters = false }.buttonStyle(.accentAction) }
        }.padding(20).frame(width: 320).tint(SmallibreTheme.accent)
    }
}

struct SaveLibraryFilterView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error: String?
    @State private var saving = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("Save this view")).font(.system(size: 20, weight: .bold))
            Text(L("Keep this search and its filters in the sidebar. Matching books update automatically."))
                .font(.system(size: 13)).foregroundStyle(SmallibreTheme.text2)
            DesignTextField(placeholder: L("View name"), text: $name, bordered: true).accessibilityLabel(L("View name"))
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(SmallibreTheme.destructive) }
            HStack {
                Spacer()
                Button(L("Cancel")) { dismiss() }.buttonStyle(.control).keyboardShortcut(.cancelAction).disabled(saving)
                Button(L("Save View")) {
                    saving = true
                    Task {
                        do { try await model.saveCurrentFilter(name: name) }
                        catch { self.error = error.localizedDescription }
                        saving = false
                    }
                }.buttonStyle(.accentAction).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || saving)
            }
        }.padding(24).frame(width: 420).background(SmallibreTheme.sheet).foregroundStyle(SmallibreTheme.text)
    }
}
