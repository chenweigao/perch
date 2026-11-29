import SwiftUI
import WorkbenchCore

enum SidebarPage { case home, inbox, archive, sessions, other }

/// The machine the sidebar's footer card names (grounded style): the selected
/// session's, else the first configured, with how many machines there are.
struct SidebarEnvironmentHost: Equatable {
    var name: String
    var isLocal: Bool
    var count: Int
}

/// Only the middle scrolls. The workspace overlay owns the floating glass.
struct WorkspaceSidebarShell<Rows: View, Environments: View>: View {
    let page: SidebarPage
    let attentionCount: Int
    let environmentSummary: String
    var environmentNeedsAttention = false
    /// Named on the footer card; nil until a machine is configured.
    var environmentHost: SidebarEnvironmentHost? = nil
    let onSearch: () -> Void
    let onNew: () -> Void
    let onHome: () -> Void
    let onInbox: () -> Void
    let onArchive: () -> Void
    var onAllSessions: (() -> Void)? = nil
    /// Set while no machine is configured: the footer then offers the add-machine sheet.
    var onAddMachine: (() -> Void)? = nil
    var scrollRows = true
    var scrollTargetID: String? = nil
    @ViewBuilder let rows: Rows
    @ViewBuilder let environments: Environments
    @State private var showSettings = false
    @State private var showEnvironments = false
    @Environment(\.openSettings) private var openSettings
    @AppStorage(WorkbenchSurfaceStyle.defaultsKey) private var surfaceStyle: WorkbenchSurfaceStyle = .grounded
    /// Grounded: 新建会话 and the machine card are anchor cards at the column's ends.
    private var grounded: Bool { surfaceStyle == .grounded }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Qoder-style navigation: one vertical list of page entries above the
            // sessions. Content-hosted controls stay below the native toolbar,
            // where both mouse clicks and accessibility can reach them.
            VStack(alignment: .leading, spacing: SidebarMetrics.rowSpacing) {
                navigation("新建会话", symbol: "square.and.pencil", anchor: grounded, action: onNew)
                    .help("新建会话 · ⌘N")
                    .accessibilityLabel("新建会话").accessibilityIdentifier("sidebar.new")
                    .padding(.bottom, grounded ? SidebarMetrics.anchorSpacing : 0)
                navigation("工作台", symbol: "square.grid.2x2", selected: page == .home, action: onHome)
                    .help("工作台").accessibilityIdentifier("sidebar.home")
                navigation("待处理", symbol: "tray", selected: page == .inbox, count: attentionCount, action: onInbox)
                    .help("待处理")
                    .accessibilityValue(attentionCount > 0 ? Text("\(attentionCount) 项待处理") : Text(""))
                    .accessibilityIdentifier("sidebar.inbox")
                navigation("搜索", symbol: "magnifyingglass", action: onSearch)
                    .help("搜索项目与会话 · ⌘K")
                    .accessibilityLabel("搜索项目与会话").accessibilityIdentifier("sidebar.search")
            }.padding(.horizontal, SidebarMetrics.listInset).padding(.bottom, 4)
            if scrollRows {
            ScrollViewReader { proxy in
            ScrollView {
                // Project rows are bounded until explicitly expanded. Keep stable
                // eager layout when selection and catalog order change together.
                VStack(alignment: .leading, spacing: SidebarMetrics.rowSpacing) { rows }
                    .padding(.horizontal, SidebarMetrics.listInset).padding(.bottom, 8)
            }.scrollIndicators(.hidden)
                // Rows fade out at the edges instead of being cut off mid-line.
                .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
                .onChange(of: scrollTargetID, initial: true) { _, target in
                    // Visible selections stay under the pointer. Offscreen selections
                    // (for example from search) move only enough to become visible.
                    // Catalog regrouping alone must not pull the reader back here.
                    if let target { proxy.scrollTo(target) }
                }
            }
            } else { rows.padding(.horizontal, SidebarMetrics.listInset).padding(.bottom, 10) }
            // A faint rule sets the fixed entries apart from the scrolling list,
            // inset to the title column like Qoder's. Shortcuts live in tooltips.
            VStack(alignment: .leading, spacing: SidebarMetrics.rowSpacing) {
                Rectangle().fill(WorkbenchTheme.Stroke.hairline).frame(height: 1)
                    .padding(.horizontal, SidebarMetrics.rowInset).padding(.bottom, 4)
                    .accessibilityHidden(true)
                if let onAddMachine {
                    // First run: adding a machine is one visible row, not only ⚙ → 环境管理 → +.
                    navigation("添加机器…", symbol: "server.rack", action: onAddMachine)
                        .help("添加机器… · ⇧⌘N")
                        .accessibilityIdentifier("sidebar.addMachine")
                }
                if let onAllSessions {
                    navigation("全部会话", symbol: "bubble.left.and.bubble.right", selected: page == .sessions,
                               action: onAllSessions)
                        .help("全部会话").accessibilityIdentifier("sidebar.allSessions")
                }
                settingsRow
                    .padding(.top, grounded ? SidebarMetrics.anchorSpacing : 0)
            }.padding(.horizontal, SidebarMetrics.listInset).padding(.top, 4).padding(.bottom, 8)
        }.font(.system(size: WorkbenchTheme.Typography.body)).frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.sidebarInkSelection, grounded)
    }

    private var settingsRow: some View {
        Button {
            showEnvironments = false
            showSettings.toggle()
        } label: {
            if grounded { machineLabel } else { settingsLabel }
        }.buttonStyle(SidebarNavigationStyle(selected: showSettings, anchor: grounded))
            .help("设置与环境 · ⌘,").accessibilityLabel("设置与环境")
            .accessibilityIdentifier("sidebar.settings")
            .accessibilityValue(environmentNeedsAttention ? Text("环境需要处理") : Text(verbatim: environmentHost?.name ?? ""))
            .popover(isPresented: $showSettings, arrowEdge: .trailing) {
                if showEnvironments {
                    // The environments page replaces the menu in place, so it
                    // leads back to it like any pushed page.
                    VStack(alignment: .leading, spacing: 0) {
                        navigation("设置与环境", symbol: "chevron.left") { showEnvironments = false }
                            .accessibilityIdentifier("sidebar.settings.back")
                            .padding([.horizontal, .top], 10)
                        environments
                    }.font(.system(size: WorkbenchTheme.Typography.body))
                        // A menu, not the column: its current page keeps the wash.
                        .environment(\.sidebarInkSelection, false)
                } else {
                    VStack(spacing: 3) {
                        navigation("环境管理", symbol: "server.rack") { showEnvironments = true }
                            .help(environmentSummary)
                        if environmentNeedsAttention {
                            Text("环境需要处理").font(.subheadline).foregroundStyle(WorkbenchTheme.Status.attention)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
                        }
                        navigation("已归档会话", symbol: "archivebox", selected: page == .archive) {
                            showSettings = false
                            onArchive()
                        }
                        Divider().padding(.vertical, 3)
                        navigation("通用设置", symbol: "gearshape", shortcut: "⌘,") {
                            showSettings = false
                            openSettings()
                        }
                    }.font(.system(size: WorkbenchTheme.Typography.body)).padding(10).frame(width: 220)
                        .environment(\.sidebarInkSelection, false)
                }
            }
    }

    /// Airy footer: a plain row like the page entries above it.
    private var settingsLabel: some View {
        HStack(spacing: SidebarMetrics.labelSpacing) {
            Image(systemName: "gearshape").font(.system(size: SidebarMetrics.iconSize, weight: .regular)).imageScale(.medium)
                .frame(width: SidebarMetrics.iconWidth)
            Text("设置与环境").lineLimit(1)
            Spacer(minLength: 4)
            if environmentNeedsAttention {
                Circle().fill(WorkbenchTheme.Status.attention).frame(width: 6, height: 6)
            }
        }.font(.system(size: SidebarMetrics.navigationSize)).foregroundStyle(WorkbenchTheme.ink)
            .padding(.horizontal, SidebarMetrics.rowInset).frame(height: SidebarMetrics.navigationHeight)
            .contentShape(Rectangle())
    }

    /// Grounded footer: the card names the machine the current session runs on
    /// (agy's SSH card), counts the others, and its gear says it opens settings.
    /// It opens the same menu as the airy row; attention keeps its orange dot.
    private var machineLabel: some View {
        HStack(spacing: SidebarMetrics.labelSpacing) {
            Image(systemName: environmentHost?.isLocal == true ? "desktopcomputer" : "server.rack")
                .font(.system(size: SidebarMetrics.iconSize, weight: .regular)).imageScale(.medium)
                .frame(width: SidebarMetrics.iconWidth)
            if let host = environmentHost {
                Text(verbatim: host.name).lineLimit(1).truncationMode(.middle)
                if host.count > 1 {
                    Text(verbatim: "+\(host.count - 1)").font(.system(size: SidebarMetrics.detailSize)).monospacedDigit()
                        .foregroundStyle(WorkbenchTheme.quiet).fixedSize()
                }
            } else {
                Text("设置与环境").lineLimit(1)
            }
            Spacer(minLength: 4)
            if environmentNeedsAttention {
                Circle().fill(WorkbenchTheme.Status.attention).frame(width: 6, height: 6)
            }
            Image(systemName: "gearshape")
                .font(.system(size: SidebarMetrics.actionGlyphSize, weight: .medium)).foregroundStyle(.secondary)
        }.font(.system(size: SidebarMetrics.navigationSize)).foregroundStyle(WorkbenchTheme.ink)
            .padding(.horizontal, SidebarMetrics.rowInset).frame(height: SidebarMetrics.navigationHeight)
            .contentShape(Rectangle())
    }

    /// One page entry: icon and title in ink, the orange attention count trailing.
    /// The selected page carries the row's selection — the ink fill when grounded —
    /// like a selected session. An anchor entry is drawn as a card (grounded 新建会话).
    private func navigation(_ title: LocalizedStringKey, symbol: String, selected: Bool = false,
                            count: Int = 0, shortcut: String? = nil, anchor: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: SidebarMetrics.labelSpacing) {
                Image(systemName: symbol).font(.system(size: SidebarMetrics.iconSize, weight: .regular)).imageScale(.medium)
                    .frame(width: SidebarMetrics.iconWidth)
                Text(title).lineLimit(1); Spacer(minLength: 4)
                if count > 0 {
                    // Orange, like a task group's attention count: something waits on the reader.
                    Text("\(count)").font(.system(size: SidebarMetrics.detailSize, weight: .medium)).monospacedDigit()
                        .foregroundStyle(SidebarRowAttention())
                }
                if let shortcut { shortcutHint(shortcut) }
            }.font(.system(size: SidebarMetrics.navigationSize))
                .foregroundStyle(SidebarRowInk())
                .padding(.horizontal, SidebarMetrics.rowInset).frame(height: SidebarMetrics.navigationHeight).contentShape(Rectangle())
        }.buttonStyle(SidebarNavigationStyle(selected: selected, anchor: anchor)).accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// ⌘K, ⌘, and the like: verbatim, one size and tone in every row.
    private func shortcutHint(_ shortcut: String) -> some View {
        Text(shortcut).font(.system(size: SidebarMetrics.shortcutSize)).foregroundStyle(.tertiary).fixedSize()
    }
}

/// The header and row list have separate lifetimes; collapse never navigates.
struct SidebarProjectHeader: View {
    let project: SidebarProject
    let expanded: Bool
    let canCreate: Bool
    let onToggle: () -> Void
    let onNew: () -> Void
    @State private var hovered = false
    @State private var pressed = false
    private enum Focus { case toggle, create }
    @FocusState private var focused: Focus?

    var body: some View {
        // One highlight spans the whole row, the count / + column included, like the
        // other rows. + keeps its own hit target and hover inside it.
        HStack(spacing: 0) {
            Button(action: onToggle) {
                // Chevron, then the icon in the column its sessions use below it.
                HStack(spacing: 0) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
                        .frame(width: SidebarMetrics.disclosureWidth)
                        .padding(.trailing, SidebarMetrics.disclosureSpacing)
                    Image(systemName: project.location == nil ? "bubble.left.and.bubble.right" : "folder")
                        .font(.system(size: SidebarMetrics.iconSize)).imageScale(.medium).foregroundStyle(.secondary)
                        .frame(width: SidebarMetrics.iconWidth)
                        .padding(.trailing, SidebarMetrics.labelSpacing)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(project.title).font(.system(size: SidebarMetrics.titleSize, weight: .medium)).lineLimit(1)
                        if project.disambiguate, let detail = project.detail {
                            Text(detail).font(.system(size: SidebarMetrics.detailSize)).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                    Spacer(minLength: 4)
                }.padding(.leading, SidebarMetrics.rowInset)
                    .frame(height: project.disambiguate ? SidebarMetrics.subtitleRowHeight : SidebarMetrics.rowHeight)
                    .contentShape(Rectangle())
            }.buttonStyle(SidebarPressStyle(pressed: $pressed)).focused($focused, equals: .toggle)
                .help(project.detail ?? project.title)
                .accessibilityLabel(project.title)
                .accessibilityValue(expanded ? Text("已展开") : Text("已收起"))
                .accessibilityIdentifier("sidebar.project.\(project.id)")
                .contextMenu { Button("在此项目新建会话", action: onNew).disabled(!canCreate) }
            ZStack {
                Text("\(project.sessions.count)").font(.system(size: SidebarMetrics.detailSize)).monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .opacity(hovered || focused != nil ? 0 : 1).accessibilityHidden(true)
                Button(action: onNew) {
                    // Fills the 28 pt trailing column; the row stays taller than the button.
                    SidebarActionGlyph(systemName: "plus").frame(width: 28, height: 28).contentShape(Rectangle())
                }
                    .buttonStyle(SidebarNavigationStyle()).disabled(!canCreate)
                    .focused($focused, equals: .create)
                    .help("在此项目新建会话").accessibilityLabel("在此项目新建会话")
                    .opacity(hovered || focused != nil ? 1 : 0).allowsHitTesting(hovered || focused != nil)
            }.frame(width: 28)
        }.background { SidebarHighlight(hovered: hovered, pressed: pressed) }
            .contentShape(Rectangle()).onHover { hovered = $0 }
            .padding(.top, 2)
    }
}

/// The main button of a row that draws its own full-width highlight: it reports
/// the press to the row instead of drawing a background of its own.
struct SidebarPressStyle: ButtonStyle {
    @Binding var pressed: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onChange(of: configuration.isPressed) { _, isPressed in pressed = isPressed }
    }
}

/// The header of a folding section. The whole row toggles; like Finder's sidebar,
/// the chevron appears on hover or keyboard focus, and stays while the section is
/// folded so hidden rows are never a surprise. Hover state lives here, not in the
/// sidebar body.
struct SidebarFoldHeader: View {
    let title: Text
    var count: Int? = nil
    @Binding var expanded: Bool
    let id: String
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing: 0) {
                SidebarSectionTitle(title: title, count: count, expanded: expanded,
                                    showsDisclosure: hovered || focused || !expanded)
                Spacer(minLength: 0)
            }.padding(.horizontal, SidebarMetrics.rowInset)
                .frame(height: SidebarMetrics.sectionHeaderHeight).contentShape(Rectangle())
        }.buttonStyle(SidebarNavigationStyle()).focused($focused)
            .onHover { hovered = $0 }
            .accessibilityLabel(title)
            .accessibilityValue(expanded ? Text("已展开") : Text("已收起"))
            .accessibilityIdentifier("sidebar.section.\(id)")
    }
}

struct SidebarSection<Content: View, Actions: View>: View {
    let title: LocalizedStringKey
    let id: String
    let content: Content
    let actions: Actions
    @AppStorage private var isExpanded: Bool

    init(_ title: LocalizedStringKey, id: String, @ViewBuilder content: () -> Content,
         @ViewBuilder actions: () -> Actions) {
        self.title = title; self.id = id
        self.content = content(); self.actions = actions()
        _isExpanded = AppStorage(wrappedValue: true, "sidebar.\(id).expanded")
    }

    init(_ title: LocalizedStringKey, id: String, @ViewBuilder content: () -> Content) where Actions == EmptyView {
        self.init(title, id: id, content: content, actions: { EmptyView() })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                SidebarFoldHeader(title: Text(title), expanded: $isExpanded, id: id)
                actions
            }.font(.system(size: SidebarMetrics.sectionTitleSize)).foregroundStyle(.secondary)
                .padding(.top, SidebarMetrics.sectionTopSpacing).padding(.bottom, SidebarMetrics.sectionBottomSpacing)
            if isExpanded { content }
        }
    }
}

/// Animate the navigation background alone; labels and page changes stay immediate.
struct SidebarNavigationStyle: ButtonStyle {
    var selected = false
    /// Drawn as an anchor card instead of a row wash (grounded 新建会话 and machine card).
    var anchor = false
    func makeBody(configuration: Configuration) -> some View {
        SidebarNavigationBody(configuration: configuration, selected: selected, anchor: anchor)
    }
}

private struct SidebarNavigationBody: View {
    let configuration: ButtonStyleConfiguration
    let selected: Bool
    let anchor: Bool
    @State private var hovered = false
    @Environment(\.sidebarInkSelection) private var inkSelection
    var body: some View {
        // Grounded: the selected page is the ink fill, and its label reads on it.
        let inked = selected && inkSelection && !anchor
        configuration.label.contentShape(Rectangle())
            .environment(\.sidebarRowInked, inked)
            .background {
                if anchor {
                    SidebarAnchorCard(selected: selected, hovered: hovered, pressed: configuration.isPressed)
                } else {
                    SidebarHighlight(selected: selected, hovered: hovered, pressed: configuration.isPressed, ink: inked)
                }
            }
            .onHover { hovered = $0 }
    }
}
