import SwiftUI

struct TabStripView: View {
    private let ws = Workspace.shared

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(ws.tabs) { tab in
                            TabChip(tab: tab).id(tab.id)
                                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                        }
                        IconButton(symbol: "plus", help: "New Request (⌘T)", size: 13) { ws.newTab() }
                            .padding(.leading, 4)
                    }
                    .padding(.vertical, 4)
                    .animation(Motion.panel, value: ws.tabs.map(\.id))
                }
                .onChange(of: ws.selectedTabID) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TabChip: View {
    let tab: RequestTab
    private let ws = Workspace.shared
    @State private var hovering = false

    var body: some View {
        let selected = ws.selectedTabID == tab.id
        let loading = ws.responses[tab.id]?.isLoading ?? false

        HStack(spacing: 7) {
            MethodBadge(method: tab.draft.method, size: 10.5)
            Text(tab.draft.name)
                .font(.app(12.5, selected ? .medium : .regular))
                .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
                .opacity(tab.isPreview ? 0.8 : 1)
                .lineLimit(1)
                // URL-like names share a host; keep the end of the path visible.
                .truncationMode(.middle)
                .frame(maxWidth: 190)
            ZStack {
                if loading {
                    ProgressView().controlSize(.mini)
                } else if hovering || (selected && !tab.isDirty) {
                    Button { ws.close(tab.id) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(hovering ? Theme.hover : .clear))
                    }
                    .buttonStyle(.plain)
                    .help("Close Tab (⌘W)")
                } else if tab.isDirty {
                    Circle().fill(Theme.secondaryText).frame(width: 6, height: 6)
                }
            }
            .frame(width: 16, height: 16)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(height: 32)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.surface : (hovering ? Theme.hover : .clear)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Theme.line : .clear))
        .animation(Motion.quick, value: selected)
        .contentShape(Rectangle())
        .onTapGesture { ws.selectedTabID = tab.id }
        .onHover { hovering = $0 }
        .help(tab.isPreview ? "\(tab.draft.name): preview. Edit it or double-click in the sidebar to keep it open." : tab.draft.url)
        .contextMenu {
            Button("Close Tab") { ws.close(tab.id) }
            Button("Close Other Tabs") { ws.closeOthers(tab.id) }
            Button("Close All Tabs") { ws.closeAll() }
            Divider()
            Button("Duplicate Tab") { ws.duplicateTab(tab.id) }
            Button("Copy as cURL") { ws.copy(ws.curl(for: tab), "cURL") }
        }
    }
}
