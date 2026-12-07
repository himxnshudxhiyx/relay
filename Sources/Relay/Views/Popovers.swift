import SwiftUI

// MARK: - Environment

/// The top bar's environment pill and its switcher.
struct EnvironmentPill: View {
    @Bindable private var ws = Workspace.shared
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                if let environment = ws.activeEnvironment {
                    Circle().fill(Self.dot(environment)).frame(width: 7, height: 7)
                }
                Text(ws.activeEnvironment?.name ?? "No environments")
                    .font(.app(13, .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(Capsule().fill(Theme.surface))
            .overlay(Capsule().strokeBorder(open ? Theme.accent : Theme.line, lineWidth: open ? 1.5 : 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Active environment: variables like {{baseUrl}} come from here")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            EnvironmentList { open = false }
        }
        .task {
            // Snapshot runs open a popover once the window is up.
            guard Self.openOnLaunch else { return }
            try? await Task.sleep(for: .seconds(1))
            open = true
        }
    }

    /// Production reads red at a glance, staging amber, everything else green.
    static func dot(_ environment: APIEnvironment) -> Color {
        let name = environment.name.lowercased()
        if name.contains("prod") || name.contains("live") { return Theme.red }
        if name.contains("stag") || name.contains("uat") || name.contains("qa") { return Theme.amber }
        return Theme.green
    }

    private static var openOnLaunch: Bool {
        #if DEBUG
        DevSnapshot.open == "environments"
        #else
        false
        #endif
    }
}

private struct EnvironmentList: View {
    let close: () -> Void
    @Bindable private var ws = Workspace.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PopoverHeading("Environment")
            ForEach(ws.environments) { environment in
                let active = environment.id == ws.activeEnvironmentID
                Button {
                    ws.activeEnvironmentID = environment.id
                    close()
                } label: {
                    HStack(spacing: 11) {
                        Circle().fill(EnvironmentPill.dot(environment)).frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(environment.name).font(.app(13, .semibold))
                            let count = environment.variables.filter { !$0.isBlank }.count
                            Text("\(count) variable\(count == 1 ? "" : "s")")
                                .font(.app(11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if active {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(active ? Theme.accentSoft : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PopoverRowStyle())
            }
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 5).padding(.horizontal, 6)
            Button {
                close()
                ws.sheet = .environments(selected: ws.activeEnvironmentID)
            } label: {
                Label("Manage environments", systemImage: "plus")
                    .font(.app(13))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PopoverRowStyle())
        }
        .padding(8)
        .frame(width: 260)
        .popoverChrome()
    }
}

// MARK: - Settings

/// The gear button: appearance, the light and dark themes, and layout.
struct SettingsButton: View {
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Theme.surface))
                .overlay(Circle().strokeBorder(open ? Theme.accent : Theme.line, lineWidth: open ? 1.5 : 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Appearance and themes")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            SettingsPanel()
        }
        .task {
            // Snapshot runs open a popover once the window is up.
            guard Self.openOnLaunch else { return }
            try? await Task.sleep(for: .seconds(1))
            open = true
        }
    }

    private static var openOnLaunch: Bool {
        #if DEBUG
        DevSnapshot.open == "settings"
        #else
        false
        #endif
    }
}

private struct SettingsPanel: View {
    @AppStorage("appearance") private var appearance = AppAppearance.system
    @AppStorage("layout") private var layout = PaneLayout.sideBySide
    @Bindable private var themes = ThemeStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PopoverHeading("Appearance")
            HStack(spacing: 8) {
                ForEach([AppAppearance.light, .dark, .system]) { option in
                    AppearanceCard(option: option, selected: appearance == option) { appearance = option }
                }
            }
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 4)

            PopoverHeading("Light theme")
            ForEach(Palette.lightIDs) { id in
                ThemeRow(id: id, isDefault: id == Palette.lightIDs[0], selected: themes.light == id) { themes.light = id }
            }
            PopoverHeading("Dark theme").padding(.top, 4)
            ForEach(Palette.darkIDs) { id in
                ThemeRow(id: id, isDefault: id == Palette.darkIDs[0], selected: themes.dark == id) { themes.dark = id }
            }

            Text("System follows your Mac's appearance and switches between the two themes picked above.")
                .font(.app(11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)

            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 4)
            HStack {
                PopoverHeading("Response")
                Spacer()
                PillPicker(options: [(PaneLayout.sideBySide, "Beside"), (.stacked, "Below")],
                           selection: Binding(get: { layout }, set: { value in withAnimation(Motion.panel) { layout = value } }))
                    .frame(width: 150)
            }
        }
        .padding(14)
        .frame(width: 300)
        .popoverChrome()
        .animation(Motion.quick, value: appearance)
    }
}

private struct AppearanceCard: View {
    let option: AppAppearance
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 16))
                Text(option.title).font(.app(12.5, .medium))
            }
            .foregroundStyle(selected ? Theme.accent : Theme.text)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.accentSoft : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.accent : Theme.line, lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var icon: String {
        switch option {
        case .light:  return "sun.max"
        case .dark:   return "moon"
        case .system: return "display"
        }
    }
}

private struct ThemeRow: View {
    let id: Palette.ID
    let isDefault: Bool
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let p = id.palette
        Button(action: action) {
            HStack(spacing: 10) {
                HStack(spacing: 3) {
                    ForEach([p.accent, p.green, p.amber], id: \.self) { hex in
                        Circle().fill(Color(nsColor: NSColor(hex: hex))).frame(width: 6, height: 6)
                    }
                }
                .frame(width: 34, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: NSColor(hex: p.canvas))))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line))
                Text(p.name).font(.app(13, selected ? .semibold : .regular))
                Spacer(minLength: 6)
                if isDefault {
                    Text("Default").font(.app(11.5)).foregroundStyle(.secondary)
                }
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .opacity(selected ? 1 : 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.accentSoft : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PopoverRowStyle())
    }
}

// MARK: - Shared

private struct PopoverHeading: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(.app(11, .semibold))
            .kerning(0.6)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
    }
}

/// A row that tints on hover, for lists inside popovers.
private struct PopoverRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverRow(pressed: configuration.isPressed) { configuration.label }
    }

    private struct HoverRow<Label: View>: View {
        let pressed: Bool
        @ViewBuilder let label: () -> Label
        @State private var hovering = false

        var body: some View {
            label()
                .background(RoundedRectangle(cornerRadius: 8).fill(pressed || hovering ? Theme.hover : .clear))
                .onHover { hovering = $0 }
        }
    }
}

private extension View {
    func popoverChrome() -> some View {
        self
            .foregroundStyle(Theme.text, Theme.secondaryText, Theme.secondaryText.opacity(0.7))
            .tint(Theme.accent)
            .presentationBackground(Theme.surface)
    }
}
