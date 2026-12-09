import SwiftUI

struct RootView: View {
    @Bindable private var ws = Workspace.shared
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(toggleSidebar: toggleSidebar)
                .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 440)
                .toolbar(removing: .sidebarToggle)
        } detail: {
            VStack(spacing: 0) {
                TopBar(sidebarHidden: columns == .detailOnly, toggleSidebar: toggleSidebar)
                Rectangle().fill(Theme.line).frame(height: 1)
                ZStack {
                    if let id = ws.selectedTabID, ws.tab(id) != nil {
                        // A fresh view per tab, so editors don't carry undo history or scroll position across tabs.
                        RequestView(tabID: id).id(id)
                            .transition(.opacity)
                    } else {
                        WelcomeView()
                    }
                }
                .animation(Motion.quick, value: ws.selectedTabID)
            }
            // The title bar is hidden: the top bar is the window's top edge.
            .ignoresSafeArea(.container, edges: .top)
            .background(Theme.canvas.ignoresSafeArea())
        }
        .font(.app(13))
        .tint(Theme.accent)
        .foregroundStyle(Theme.text, Theme.secondaryText, Theme.secondaryText.opacity(0.7))
        .sheet(item: $ws.sheet) { sheet in
            sheetView(sheet)
                .font(.app(13))
                .tint(Theme.accent)
                .foregroundStyle(Theme.text, Theme.secondaryText, Theme.secondaryText.opacity(0.7))
        }
        .overlay(alignment: .bottom) {
            if let toast = ws.toast {
                Text(toast)
                    .font(.app(12.5, .medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Theme.line))
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(duration: 0.28), value: ws.toast)
    }

    private func toggleSidebar() {
        withAnimation(Motion.panel) { columns = columns == .detailOnly ? .all : .detailOnly }
    }

    @ViewBuilder
    private func sheetView(_ sheet: ActiveSheet) -> some View {
        switch sheet {
        case .importer(let paste):             ImportSheet(pasteMode: paste)
        case .environments(let selected):      EnvironmentsSheet(selection: selected)
        case .collectionSettings(let id):      CollectionSettingsSheet(collectionID: id)
        case .folderSettings(let c, let f):    FolderSettingsSheet(collectionID: c, folderID: f)
        case .saveRequest(let tab):            SaveRequestSheet(tabID: tab)
        case .benchmark(let tab):              BenchmarkSheet(tabID: tab)
        }
    }
}

// MARK: - Top bar

/// Tabs on the left, environment and settings on the right, in the row the
/// title bar used to take. Its empty space drags the window.
private struct TopBar: View {
    let sidebarHidden: Bool
    let toggleSidebar: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if sidebarHidden {
                // Room for the traffic lights.
                Color.clear.frame(width: 64, height: 1)
                IconButton(symbol: "sidebar.left", help: "Show Sidebar", size: 13, action: toggleSidebar)
            }
            TabStripView()
            Spacer(minLength: 8)
            EnvironmentPill()
            SettingsButton()
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .frame(height: TopBar.height)
        .background(WindowDragArea())
        .background(Theme.canvas)
    }

    static let height: CGFloat = 52
}

/// Empty window space that drags the window, and on double-click does what
/// System Settings › Desktop & Dock says a title bar double-click does.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        /// An empty toolbar makes the title bar as tall as the top bar, which
        /// centres the traffic lights on it.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.toolbar == nil else { return }
            let toolbar = NSToolbar(identifier: "relay.titlebar")
            toolbar.showsBaselineSeparator = false
            window.toolbar = toolbar
            window.toolbarStyle = .unified
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize": window.miniaturize(nil)
                case "None":     break
                default:         window.zoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }
}

// MARK: - Welcome

private struct WelcomeView: View {
    private let ws = Workspace.shared

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 10) {
                AppGlyph(size: 68)
                Text("Relay").font(.app(28, .bold))
                Text("Build a request, send it, read the response.")
                    .font(.app(13))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                WelcomeAction(symbol: "plus.square.on.square", title: "New Request", keys: "⌘T") { ws.newTab() }
                WelcomeAction(symbol: "square.and.arrow.down", title: "Import Collection", keys: "⌘O") { ws.sheet = .importer(paste: false) }
                WelcomeAction(symbol: "terminal", title: "Paste cURL", keys: "⇧⌘I") { ws.sheet = .importer(paste: true) }
            }

            if !ws.history.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("RECENT")
                        .font(.app(10.5, .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 10)
                    ForEach(ws.history.prefix(5)) { entry in
                        RecentRow(entry: entry)
                    }
                }
                .frame(width: 540)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct RecentRow: View {
    let entry: HistoryEntry
    private let ws = Workspace.shared
    @State private var hovering = false

    var body: some View {
        Button { ws.openHistory(entry) } label: {
            HStack(spacing: 10) {
                MethodBadge(method: entry.request.method, size: 10.5)
                    .frame(width: 48, alignment: .leading)
                Text(entry.request.url)
                    .font(.code(12))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if let status = entry.status {
                    Text("\(status)").font(.app(11.5, .semibold)).foregroundStyle(Theme.status(status))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7).fill(hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct WelcomeAction: View {
    let symbol: String
    let title: String
    let keys: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(Theme.accent)
                Text(title).font(.app(12.5, .semibold))
                KeyHint(keys: keys)
            }
            .frame(width: 160, height: 124)
            .background(RoundedRectangle(cornerRadius: 12).fill(hovering ? Theme.accentSoft : Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(hovering ? Theme.accent.opacity(0.4) : Theme.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// The app icon, drawn in SwiftUI to match tools/MakeIcon.swift.
struct AppGlyph: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(Theme.accentFill)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
            )
            .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
    }
}
