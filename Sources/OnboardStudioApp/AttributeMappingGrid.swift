import AppKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// One row per attribute, three columns, at whichever level of the chain the window is editing.
///
/// Laid out as columns rather than stacked, which is the whole reason for the window: the source,
/// what it is read in and what it is shown in are one row of a table, not three lines of a list.
struct AttributeMappingGrid: View {
    /// What the level being edited resolves to, and what the file in view offers it.
    let table: AttributeTable
    /// What was typed in the window's filter field. While there is any, every attribute is
    /// searched, not just the ones the file supplies: typing a name is asking for it.
    let filter: String
    /// Bumped by Return in the filter field, which moves focus to the first row left.
    let filterSubmits: Int
    @Binding var showAll: Bool
    var focus: FocusState<AttributeFocus?>.Binding
    /// Set when the next step's Map Attributes… opened the window: the keyboard goes to the first
    /// attribute the gauges wait for, and this is cleared (#755).
    @Binding var focusFirstWaiting: Bool

    /// What a row's menu does, by attribute (#932).
    let actions: (ChannelRole) -> AttributeRowActions
    var typing: ((AttributeFocus, Bool) -> Void)?
    let write: (ChannelRole, AttributeMapping) -> Void

    // The table's columns are the one thing here the content genuinely fixes: every row has to line
    // up under the header. They scale with the text so nothing clips at larger sizes.
    @ScaledMetric(relativeTo: .body) private var sourceWidth: CGFloat = 220
    @ScaledMetric(relativeTo: .body) private var unitWidth: CGFloat = 130
    @ScaledMetric(relativeTo: .body) private var menuWidth: CGFloat = 24
    @ScaledMetric(relativeTo: .body) private var columnSpacing: CGFloat = 8
    @ScaledMetric(relativeTo: .body) private var rowInset: CGFloat = 4

    var body: some View {
        // Worked out once for the whole pass: the rows come from the waiting attributes, and both
        // are asked for in several places (#973).
        let listing = listing
        // The notice sits above the table rather than in a safe-area inset of it. An inset whose
        // height settles only once its words wrap moved the scroll view's content under the pinned
        // header after it had been laid out, so the window opened with its first row half hidden
        // (#789). Above the scroll view, it leaves the content where it starts.
        return VStack(spacing: 0) {
            if let problem = table.problem {
                problemLine(problem)
                    .background(.bar)
                Divider()
            }
            if let follow = table.followLogbook {
                offerToFollow(follow)
                    .background(.bar)
                Divider()
            }
            if let notice = table.notice {
                unnamedChannels(notice)
                    .background(.bar)
                Divider()
            }
            Group {
                if listing.rows.isEmpty {
                    ContentUnavailableView.search(text: filter)
                } else {
                    rows(listing)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                footer
            }
            .background(.bar)
        }
        .onChange(of: filterSubmits) {
            if let first = self.listing.rows.first { focus.wrappedValue = .source(first.identifier) }
        }
    }

    /// A stack rather than a `List`: a `List` is a table view that keeps Tab to itself, so the
    /// keyboard could not get from one row's field to the next (#200). In a stack the key-view
    /// loop is the reading order — along a row, then down to the next.
    private func rows(_ listing: Listing) -> some View {
        let columns = table.columns
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    Section {
                        ForEach(Array(listing.rows.enumerated()), id: \.element.identifier) { index, role in
                            AttributeRow(
                                role: role, chain: table.chain, columns: columns.columns,
                                columnDetails: columns.details, likely: columns.likely.columns[role] ?? [],
                                likelyNotes: columns.likely.notes[role] ?? [:],
                                likelyAxes: columns.likelyAxes[role] ?? [],
                                detected: columns.unit(
                                    of: role, from: table.chain.resolved(role.identifier).source),
                                detectedSource: columns.sources[role.identifier],
                                waiting: listing.waiting[role.identifier],
                                sourceWidth: sourceWidth, unitWidth: unitWidth, columnSpacing: columnSpacing,
                                menuWidth: menuWidth, focus: focus, actions: actions(role), typing: typing,
                                write: { write(role, $0) }
                            )
                            .padding(.horizontal)
                            .padding(.vertical, rowInset)
                            .background(index.isMultiple(of: 2) ? Color.clear : Self.alternateRow)
                            .id(role.identifier)
                        }
                    } header: {
                        headerRow
                    }
                }
            }
            // The first attribute gauges wait for, when there is one: it is what needs doing (#755).
            .defaultFocus(focus, (listing.firstWaiting ?? listing.rows.first).map { .source($0.identifier) })
            .onChange(of: focusFirstWaiting, initial: true) { _, asked in
                guard asked else { return }
                focusFirstWaiting = false
                guard let first = self.listing.firstWaiting else { return }
                proxy.scrollTo(first.identifier, anchor: .center)
                // A row the lazy stack has only just made has no field to focus yet, and a window
                // that is still opening takes no focus until it is key: ask until it holds.
                //
                // A window that was already open, with the keyboard put in another field by a
                // click, takes no notice of the focus state at all: AppKit is asked instead, see
                // `AttributeFieldLocator` (#817).
                Task { @MainActor in await holdFocus(on: first, proxy: proxy) }
            }
        }
    }

    /// What the table lists: read it once where several parts of it are needed.
    private struct Listing {
        /// The attributes that gauges on show need and have no data for, by identifier (#755).
        let waiting: [String: WaitingChannel]
        /// The attributes listed, in the table's order.
        let rows: [ChannelRole]
        /// The first row that gauges wait for, in the table's order.
        var firstWaiting: ChannelRole? { rows.first { waiting[$0.identifier] != nil } }
    }

    private var listing: Listing { Listing(waiting: table.waiting, rows: listed) }

    /// Why the file's columns are not in the menus: it is still being read, is missing, or cannot be
    /// read. The rows stay, as a column's name can be typed (#932).
    private func problemLine(_ problem: AttributeTable.Problem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: columnSpacing) {
            if case .reading = problem {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            } else {
                Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
                    .accessibilityHidden(true)
            }
            Text(problem.text)
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("attributes.problem")
        }
        .padding(.horizontal)
        .padding(.vertical, rowInset * 2)
    }

    /// The file is a session of the Logbook with a mapping of its own here (#933).
    private func offerToFollow(_ follow: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: columnSpacing) {
            Text("The Logbook has this file as a session, and this video maps it by itself.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Follow the Logbook's Mapping…", action: follow)
                .fixedSize()
                .help("Read and show this file as the Logbook does its session, from now on")
                .accessibilityIdentifier("attributes.window.followLogbook")
        }
        .padding(.horizontal)
        .padding(.vertical, rowInset * 2)
    }

    /// The notice the data file's inspector has, above the rows (#755): Map Attributes… sends the
    /// user here, and this is where the numbered channels are chosen.
    private func unnamedChannels(_ notice: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: columnSpacing) {
            Label(notice, systemImage: "info.circle")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("attributes.window.unnamed")
            HelpLink { HelpLinks.openGuide(at: .channelsWithNoNames) }
                .help("How to tell channels with no names apart, in the user guide")
                .accessibilityIdentifier("attributes.window.unnamed.help")
        }
        .padding(.horizontal)
        .padding(.vertical, rowInset * 2)
    }

    /// The system's own second row colour, which follows dark mode and Increase Contrast.
    private static let alternateRow = Color(nsColor: NSColor.alternatingContentBackgroundColors[1])

    private var headerRow: some View {
        HStack(spacing: columnSpacing) {
            Text("Attribute").frame(maxWidth: .infinity, alignment: .leading)
            Text("From").frame(width: sourceWidth, alignment: .leading)
                .help("The column of the data file this attribute is read from")
            Text("Reads").frame(width: unitWidth, alignment: .leading)
                .help("The unit the file's numbers are in")
            Text("Shows").frame(width: unitWidth, alignment: .leading)
                .help("The unit display objects show it in, unless an object sets its own")
            Color.clear.frame(width: menuWidth, height: 0).accessibilityHidden(true)
        }
        .font(.caption).foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader)
        // On each title, as an HStack's identifier is: what a test measures the rows against.
        .accessibilityIdentifier("attributes.header")
        .padding(.horizontal)
        .padding(.vertical, rowInset)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var footer: some View {
        HStack {
            Toggle("Show every attribute", isOn: $showAll)
                .disabled(isFiltering)
                .help(
                    isFiltering
                        ? "A filter searches every attribute already"
                        : "Also list attributes this file does not supply, to map them to a column"
                )
                .accessibilityIdentifier("attributes.showAll")
            Spacer()
            Text(table.explanation).font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("attributes.explanation")
            HelpLink { HelpLinks.openGuide(at: .attributes) }
                .help("What an attribute is, and the levels it can be mapped at, in the user guide")
                .accessibilityIdentifier("attributes.help")
        }
        .padding(.horizontal)
        .padding(.vertical, rowInset * 2)
    }

    /// Attributes worth showing before every one is asked for: those this file supplies, those
    /// some level has an opinion about, and those gauges on show are waiting for (#755). Always a
    /// subset of the vocabulary (#191).
    private var interesting: Set<ChannelRole> {
        let named = table.chain.mappedRoles.union(table.waiting.keys)
        return table.columns.supplied.union(named.compactMap(ChannelRole.init(identifier:)))
            .intersection(ChannelRole.mappableAttributes)
    }

    private var isFiltering: Bool { !filter.trimmingCharacters(in: .whitespaces).isEmpty }

    private var listed: [ChannelRole] {
        if isFiltering {
            return ChannelRole.mappableAttributes.filter { role in
                role.matches(
                    filter: filter,
                    source: table.chain.resolved(role.identifier).source ?? table.columns.sources[role.identifier])
            }
        }
        if showAll { return ChannelRole.mappableAttributes }
        let interesting = interesting
        return interesting.isEmpty
            ? ChannelRole.mappableAttributes : ChannelRole.mappableAttributes.filter(interesting.contains)
    }
}

/// Where the keyboard goes when the window is asked to show what the gauges wait for.
extension AttributeMappingGrid {
    /// Puts the keyboard in `role`'s *From* field and keeps asking until it has held for a few
    /// looks in a row (#755, #817). Gives up after four seconds, so a user who moves the keyboard
    /// elsewhere at once is not fought for long.
    @MainActor
    private func holdFocus(on role: ChannelRole, proxy: ScrollViewProxy) async {
        let target = AttributeFocus.source(role.identifier)
        var held = 0
        for look in 0..<40 where held < 4 {
            // Not before the window is key, which gives its last field the keyboard back as it comes
            // forward; unless it never says so.
            let isKey = NSApp.keyWindow?.identifier?.rawValue.hasPrefix(AttributeMappingWindow.windowID) == true
            if isKey || look >= 10 {
                if focus.wrappedValue == target {
                    held += 1
                } else {
                    held = 0
                    proxy.scrollTo(role.identifier, anchor: .center)
                    // AppKit alone, when it can find the field: a focus-state write as well undoes
                    // its move (see `AttributeFieldLocator`). The focus state for a row the lazy
                    // stack has not made yet.
                    if !AttributeFieldLocator.focus("attribute.\(role.identifier).source") {
                        focus.wrappedValue = target
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
