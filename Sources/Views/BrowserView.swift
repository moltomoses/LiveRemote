import SwiftUI

/// Remote view of Live's library browser. Folders drill in; loadable items
/// load onto the track currently selected in Live (tap a track name in the
/// Mixer to choose). The speaker button previews samples through the Mac.
/// The search field queries the whole library by name on the script side.
struct BrowserView: View {
    @Environment(LiveController.self) private var live
    @State private var lastLoaded = ""
    @State private var searchText = ""
    @State private var searchTask: Task<Void, Never>?

    private var searchActive: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            searchBar
            Divider().overlay(Color.wvuGold.opacity(0.3))
            if searchActive {
                searchContent
            } else {
                folderContent
            }
            if !lastLoaded.isEmpty {
                Text("Loaded: \(lastLoaded)")
                    .font(.caption)
                    .foregroundStyle(Color.wvuGold)
                    .padding(.vertical, 6)
            }
        }
        .background(Color.wvuNavy)
        .onAppear {
            if live.browserItems.isEmpty {
                live.browseRoot()
            }
        }
        .onDisappear {
            live.stopPreview()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if !live.browserPath.isEmpty {
                Button {
                    live.browseBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 40, height: 36)
                }
            }
            Text(live.browserNames.last ?? "Library")
                .font(.headline)
                .lineLimit(1)
            Spacer()
            Button {
                live.browseRoot()
            } label: {
                Image(systemName: "house")
                    .frame(width: 40, height: 36)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search library", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { runSearch(after: .zero) }
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.wvuBlue.opacity(0.45))
        )
        .padding(.horizontal)
        .padding(.bottom, 8)
        .onChange(of: searchText) { _, text in
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchTask?.cancel()
                live.clearLibrarySearch()
            } else {
                runSearch()
            }
        }
    }

    /// Debounced kick-off: waits out the typing burst, then queries. The
    /// script walks the whole library per query, so firing on every
    /// keystroke would stack multi-hundred-ms walks on Live's UI thread.
    private func runSearch(after delay: Duration = .milliseconds(350)) {
        searchTask?.cancel()
        searchTask = Task {
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled else { return }
            live.searchLibrary(searchText)
        }
    }

    @ViewBuilder private var folderContent: some View {
        if live.browserLoading && live.browserItems.isEmpty {
            Spacer()
            ProgressView()
                .tint(Color.wvuGold)
            Spacer()
        } else if live.browserItems.isEmpty {
            Spacer()
            Text(live.isConnected ? "Empty folder" : "Connect to Ableton Live first")
                .foregroundStyle(.secondary)
            Spacer()
        } else {
            itemList
        }
    }

    @ViewBuilder private var searchContent: some View {
        if live.browserSearchUnsupported {
            Spacer()
            VStack(spacing: 10) {
                Text("Search needs a newer AbletonOSC build on your Mac. Update it from the download page, restart Live, and search lights up.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Link(destination: URL(string: "https://github.com/moltomoses/LiveRemote-AbletonOSC")!) {
                    Label("Get the update", systemImage: "arrow.down.circle")
                        .font(.caption.weight(.semibold))
                }
            }
            .padding(.horizontal, 32)
            Spacer()
        } else if live.browserSearching && live.browserSearchResults.isEmpty {
            Spacer()
            ProgressView()
                .tint(Color.wvuGold)
            Spacer()
        } else if live.browserSearchResults.isEmpty {
            Spacer()
            Text(live.isConnected ? "No matches for “\(live.browserSearchQuery)”"
                                  : "Connect to Ableton Live first")
                .foregroundStyle(.secondary)
            Spacer()
        } else {
            resultList
        }
    }

    private var resultList: some View {
        List {
            ForEach(live.browserSearchResults) { result in
                HStack(spacing: 10) {
                    Image(systemName: result.isLoadable ? "square.and.arrow.down" : "folder.fill")
                        .foregroundStyle(result.isLoadable ? Color.wvuGold : Color.wvuGold.opacity(0.6))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.name)
                            .lineLimit(1)
                        if !result.breadcrumb.isEmpty {
                            Text(result.breadcrumb)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    if result.isLoadable {
                        Button {
                            live.previewSearchResult(result)
                        } label: {
                            Image(systemName: "speaker.wave.2")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                    if result.isFolder {
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if result.isLoadable {
                        live.loadSearchResult(result)
                        lastLoaded = result.name
                    } else if result.isFolder {
                        // Jump the browser there and drop out of search
                        live.browseToSearchResult(result)
                        searchText = ""
                    }
                }
                .listRowBackground(Color.wvuBlue.opacity(0.45))
            }
            if live.browserSearchTruncated {
                Text("Best \(live.browserSearchResults.count) matches — narrow the search for more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var itemList: some View {
        List(live.browserItems) { item in
            HStack(spacing: 10) {
                Image(systemName: item.isLoadable ? "square.and.arrow.down" : "folder.fill")
                    .foregroundStyle(item.isLoadable ? Color.wvuGold : Color.wvuGold.opacity(0.6))
                    .frame(width: 24)
                Text(item.name)
                    .lineLimit(1)
                Spacer()
                if item.isLoadable {
                    Button {
                        live.previewBrowserItem(item)
                    } label: {
                        Image(systemName: "speaker.wave.2")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
                if item.isFolder {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if item.isLoadable {
                    live.loadBrowserItem(item)
                    lastLoaded = item.name
                } else if item.isFolder {
                    live.browseInto(item)
                }
            }
            .listRowBackground(Color.wvuBlue.opacity(0.45))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}
