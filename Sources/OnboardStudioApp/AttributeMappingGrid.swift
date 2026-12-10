import AppKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// One row per attribute, three columns, at whichever level of the chain the window is editing.
///
/// Laid out as columns rather than stacked, which is the whole reason for the window: the source,
/// what it is read in and what it is shown in are one row of a table, not three lines of a list.
struct AttributeMappingGrid: View {
    let scope: AttributeMappingScope
    let editor: EditorModel?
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

    @AppStorage(Preferences.attributeMappings.key) private var globalMappings = Preferences.attributeMappings.unset

    // The table's columns are the one thing here the content genuinely fixes: every row has to line
    // up under the header. They scale with the text so nothing clips at larger sizes.
    @ScaledMetric(relativeTo: .body) private var sourceWidth: CGFloat = 220
    @ScaledMetric(relativeTo: .body) private var unitWidth: CGFloat = 130
    @ScaledMetric(relativeTo: .body) private var columnSpacing: CGFloat = 8
    @ScaledMetric(relativeTo: .body) private var rowInset: CGFloat = 4

    var body: some View {
        // The notice sits above the table rather than in a safe-area inset of it. An inset whose
        // height settles only once its words wrap moved the scroll view's content under the pinned
        // header after it had been laid out, so the window opened with its first row half hidden
        // (#789). Above the scroll view, it leaves the content where it starts.
        VStack(spacing: 0) {
            if let notice = unnamedNotice {
                unnamedChannels(notice)
                    .background(.bar)
                Divider()
            }
            Group {
                if rows.isEmpty {
                    ContentUnavailableView.search(text: filter)
                } else {
                    table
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
            if let first = rows.first { focus.wrappedValue = .source(first.identifier) }
        }
    }

    /// A stack rather than a `List`: a `List` is a table view that keeps Tab to itself, so the
    /// keyboard could not get from one row's field to the next (#200). In a stack the key-view
    /// loop is the reading order — along a row, then down to the next.
    private var table: some View {
        let waiting = waiting
        let details = columnDetails
        let likely = likelyColumns
        let axes = likelyAxes
        let columns = sourceColumns
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    Section {
                        ForEach(Array(rows.enumerated()), id: \.element.identifier) { index, role in
                            AttributeRow(
                                role: role, level: scope.level, resolver: resolver, columns: columns,
                                columnDetails: details, likely: likely[role] ?? [], likelyAxes: axes[role] ?? [],
                                detected: detectedUnits[role.identifier],
                                detectedSource: detectedSources[role.identifier],
                                waiting: waiting[role.identifier],
                                sourceWidth: sourceWidth, unitWidth: unitWidth, columnSpacing: columnSpacing,
                                focus: focus,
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
            .defaultFocus(focus, (firstWaiting ?? rows.first).map { .source($0.identifier) })
            .onChange(of: focusFirstWaiting, initial: true) { _, asked in
                guard asked else { return }
                focusFirstWaiting = false
                guard let first = firstWaiting else { return }
                proxy.scrollTo(first.identifier, anchor: .center)
                // A row the lazy stack has only just made has no field to focus yet, and a window
                // that is still opening takes no focus until it is key: ask until it holds.
                //
                // A window that was already open gave its last field the keyboard back as it came
                // forward, after the ask, while the focus state went on saying the ask had held: the
                // CI recording of #817's test shows the caret left in RPM's field. So the ask waits
                // for the window to be key, and what holds is judged by the field AppKit has given
                // the keyboard, where that can be told, not by the focus state alone.
                Task { @MainActor in await holdFocus(on: first, proxy: proxy) }
            }
        }
    }

    /// The first row that gauges wait for, in the table's order.
    private var firstWaiting: ChannelRole? {
        let waiting = waiting
        return rows.first { waiting[$0.identifier] != nil }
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
            HelpLink { HelpLinks.open(.userGuide, section: "channels-with-no-names") }
                .help("How to tell channels with no names apart, in the user guide")
                .accessibilityIdentifier("attributes.window.unnamed.help")
        }
        .padding(.horizontal)
        .padding(.vertical, rowInset * 2)
    }

    /// What the file in view's inspector says of its channels with no names, if anything.
    private var unnamedNotice: String? { session.flatMap(UnnamedChannels.notice(for:)) }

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
            Text(explanation).font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier("attributes.explanation")
        }
        .padding(.horizontal)
        .padding(.vertical, rowInset * 2)
    }

    /// What this scope does, and — where the scope covers more than one file — which file the
    /// automatic values in the table are being read from, so they are not mistaken for something
    /// true of every file.
    private var explanation: String {
        let what =
            switch scope {
            case .global: "Set once here and every later import follows."
            case .project: "This project only; inputs and objects can still differ."
            case .input: "This file only, when it is the exception."
            }
        // With no file to read, there are no columns to offer — but a column's name can still be
        // typed, which is what a mapping for later imports needs.
        guard session != nil else {
            return what + " Open a data file to choose from its columns, or type a column's name."
        }
        if case .input = scope { return what }
        return what + (readFileName.map { " Reading from \($0)." } ?? "")
    }

    private var readFileName: String? {
        guard session != nil else { return nil }
        return editor?.project.dataInputs.first?.label
    }

    // MARK: - What the chain looks like from here

    private var settings: DataInputSettings? {
        scope.inputID.flatMap { editor?.project.input($0) }?.dataSettings
    }

    private var session: TelemetrySession? {
        guard let editor else { return nil }
        if let inputID = scope.inputID { return editor.sessions[inputID] }
        return editor.project.dataInputs.first.flatMap { editor.sessions[$0.id] }
    }

    private var resolver: AttributeMappingResolver {
        AttributeMappingResolver(
            global: AttributeMappingTable(json: globalMappings),
            project: editor?.project.settings.attributeMappings ?? AttributeMappingTable(),
            input: settings?.attributeMappings ?? AttributeMappingTable())
    }

    /// The columns to offer as sources. Taken from whichever file is in view even at the wider
    /// scopes: a logger writes the same columns every time, so the open file is the best list
    /// there is for saying what every later import should do.
    /// Each name once: a name the file gives more than one column is one choice, since the first
    /// of them is the one read (#789).
    private var sourceColumns: [String] { SourceColumnList.unique(session?.sourceColumns ?? []) }

    /// What tells the columns apart, by column, for the column menu: the lowest and highest value
    /// of each the file gave no name (#755), and what the others of a repeated name are (#789).
    private var columnDetails: [String: String] { session.map { SourceColumnList.details(in: $0) } ?? [:] }

    /// The columns with no name likeliest to be each attribute, which the menu offers first (#789).
    private var likelyColumns: [ChannelRole: [String]] {
        editor?.likelyColumns(for: scope.inputID ?? editor?.project.dataInputs.first?.id) ?? [:]
    }

    /// How the likeliest accelerometer axes follow the car, for the G attributes (#817).
    private var likelyAxes: [ChannelRole: [UnnamedChannels.AxisCandidate]] {
        editor?.likelyAxes(for: scope.inputID ?? editor?.project.dataInputs.first?.id) ?? [:]
    }

    /// The attributes that gauges on show need and have no data for, by identifier (#755). They
    /// are what the next step's Map Attributes… sent the user to map, so they are always listed.
    private var waiting: [String: WaitingChannel] {
        guard let editor else { return [:] }
        let mappable = Set(ChannelRole.mappableAttributes.map(\.identifier))
        return editor.channelsWaitingForData(input: scope.inputID).reduce(into: [:]) { waiting, channel in
            if mappable.contains(channel.identifier) { waiting[channel.identifier] = channel }
        }
    }

    /// The column the importer actually matched to each attribute — the channel's own name. This
    /// is what *Automatic* means in the source column, and without it a row nobody has pinned
    /// reads as though nothing were feeding it (#196).
    private var detectedSources: [String: String] {
        guard let session else { return [:] }
        return session.channels.reduce(into: [:]) { sources, entry in
            sources[entry.key.identifier] = entry.value.name
        }
    }

    private var detectedUnits: [String: TelemetryUnit] {
        guard let session else { return [:] }
        return session.channels.reduce(into: [:]) { units, entry in
            units[entry.key.identifier] = session.recordedUnit(of: entry.key)
        }
    }

    /// Attributes worth showing before every one is asked for: those this file supplies, those
    /// some level has an opinion about, and those gauges on show are waiting for (#755). Always a
    /// subset of the vocabulary (#191).
    private var interesting: Set<ChannelRole> {
        let fromData = Set(session?.orderedChannels.map(\.role) ?? [])
        let mapped = Set(resolver.mappedRoles.compactMap(ChannelRole.init(identifier:)))
        let waited = Set(waiting.keys.compactMap(ChannelRole.init(identifier:)))
        return Set(ChannelRole.mappableAttributes).intersection(fromData.union(mapped).union(waited))
    }

    private var isFiltering: Bool { !filter.trimmingCharacters(in: .whitespaces).isEmpty }

    private var rows: [ChannelRole] {
        if isFiltering {
            return ChannelRole.mappableAttributes.filter { role in
                role.matches(
                    filter: filter,
                    source: resolver.resolved(role.identifier).source ?? detectedSources[role.identifier])
            }
        }
        return showAll || interesting.isEmpty
            ? ChannelRole.mappableAttributes
            : ChannelRole.mappableAttributes.filter(interesting.contains)
    }

    private func write(_ role: ChannelRole, _ mapping: AttributeMapping) {
        switch scope {
        case .global:
            var table = AttributeMappingTable(json: globalMappings)
            table[role.identifier] = mapping
            globalMappings = table.json
        case .project:
            editor?.edit("Change Attribute Mapping") { $0.settings.attributeMappings[role.identifier] = mapping }
        case .input(let id):
            guard var new = settings else { return }
            new.attributeMappings[role.identifier] = mapping
            editor?.updateInput(id, name: "Change Attribute Mapping") { $0.kind = .data(new) }
        }
    }
}

/// Where the keyboard goes when the window is asked to show what the gauges wait for.
extension AttributeMappingGrid {
    /// Puts the keyboard in `role`'s *From* field and keeps asking until it has held for a few
    /// looks in a row, in the window as AppKit has it (#755, #817). Gives up after four seconds,
    /// so a user who moves the keyboard elsewhere at once is not fought for long.
    @MainActor
    private func holdFocus(on role: ChannelRole, proxy: ScrollViewProxy) async {
        let target = AttributeFocus.source(role.identifier)
        let field = "attribute.\(role.identifier).source"
        var held = 0
        for look in 0..<40 where held < 4 {
            // Not before the window is key, which undoes an earlier ask; unless it never says so.
            let isKey = NSApp.keyWindow?.identifier?.rawValue.hasPrefix(AttributeMappingWindow.windowID) == true
            if isKey || look >= 10 {
                let actual = Self.fieldWithTheKeyboard()
                if focus.wrappedValue == target, actual == nil || actual == field {
                    held += 1
                } else {
                    held = 0
                    proxy.scrollTo(role.identifier, anchor: .center)
                    // A focus state that already says `target` takes no notice of being told it
                    // again: cleared first, it is applied afresh.
                    if focus.wrappedValue == target {
                        focus.wrappedValue = nil
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                    focus.wrappedValue = target
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// The accessibility identifier of the text field the key window's keyboard is in, as the
    /// table's fields are named (`attribute.rpm.source`); `nil` when there is none, or it cannot be
    /// told.
    @MainActor
    private static func fieldWithTheKeyboard() -> String? {
        guard let responder = NSApp.keyWindow?.firstResponder else { return nil }
        // An edited text field hands the keyboard to the window's field editor, whose delegate it is.
        let field = ((responder as? NSTextView)?.delegate as? NSTextField) ?? (responder as? NSTextField)
        guard let identifier = field?.accessibilityIdentifier(), !identifier.isEmpty else { return nil }
        return identifier
    }
}
