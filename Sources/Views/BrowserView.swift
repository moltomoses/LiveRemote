import SwiftUI

/// Remote view of Live's library browser. Folders drill in; loadable items
/// load onto the track currently selected in Live (tap a track name in the
/// Mixer to choose). The speaker button previews samples through the Mac.
struct BrowserView: View {
    @Environment(LiveController.self) private var live
    @State private var lastLoaded = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Color.wvuGold.opacity(0.3))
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
