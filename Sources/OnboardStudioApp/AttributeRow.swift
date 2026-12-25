import ProjectModel
import SwiftUI
import TelemetryKit

/// One attribute: its name, the mapping in force, and the three columns that set it.
struct AttributeRow: View {
    let role: ChannelRole
    /// The levels it is resolved through, from the one the window is editing.
    let chain: AttributeMappingChain
    let columns: [String]
    /// What tells a column apart, by column: its range when it has no name (#755), and what the
    /// others of a repeated name are (#789).
    let columnDetails: [String: String]
    /// The columns with no name likeliest to be this attribute, best first (#789).
    let likely: [String]
    /// What the menu says beside each likely column that is no axis, by column (#894).
    var likelyNotes: [String: String] = [:]
    /// For a G attribute, how each likely accelerometer axis follows the car (#817).
    var likelyAxes: [UnnamedChannels.AxisCandidate] = []
    /// What the file said this attribute's numbers are in, if anything.
    let detected: TelemetryUnit?
    /// The column the importer matched to this attribute, if it matched one.
    let detectedSource: String?
    /// The gauges waiting for this attribute, when some are: the row says so (#755).
    let waiting: WaitingChannel?
    let sourceWidth: CGFloat
    let unitWidth: CGFloat
    /// The header's spacing, so the controls line up under their column titles.
    let columnSpacing: CGFloat
    let menuWidth: CGFloat
    var focus: FocusState<AttributeFocus?>.Binding
    /// What the row's menu does: move it up a level, or clear it (#932).
    let actions: AttributeRowActions
    var typing: ((AttributeFocus, Bool) -> Void)?
    let write: (AttributeMapping) -> Void

    /// This level's own opinions — what the pop-ups edit.
    private var mine: AttributeMapping { chain.own[role.identifier] }
    /// What the levels above already decided, which is what clearing a pop-up back to automatic
    /// leaves in place.
    private var inherited: AttributeMapping { chain.inherited(role.identifier) }
    private var resolved: AttributeMapping { mine.resolved(under: inherited) }

    /// The unit the numbers are read in once the chain has had its say — and, failing that, what
    /// the file declared. What the third column may offer follows from it: a value in kPa can be
    /// shown in bar or psi and in nothing else.
    ///
    /// Falling back to the file matters: otherwise a channel the importer read perfectly well as
    /// kPa offers no display units at all until the user redundantly tells the app it is kPa.
    private var sourceUnit: TelemetryUnit? {
        resolved.sourceUnit.map { TelemetryUnit(parsing: $0) } ?? detected
    }

    var body: some View {
        HStack(spacing: columnSpacing) {
            VStack(alignment: .leading) {
                Text(role.displayName).lineLimit(1)
                if let waiting {
                    // In place of "Automatic": nothing feeds it, and gauges on the video show
                    // nothing until a column does (#755). Wrapped, not cut: at the window's first
                    // width the middle of it went missing (#817).
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .symbolRenderingMode(.multicolor)
                            .accessibilityHidden(true)
                        Text(waiting.reason).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption).foregroundStyle(.secondary)
                } else {
                    // Two lines: what is in force, and which level it comes from (#932).
                    Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The summary truncates in the middle when the window is narrow; hovering reads it all.
            .help(waiting.map { "\($0.reason). Choose the column of the data file it is read from." } ?? summary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("attribute.\(role.identifier)")
            SourceColumnField(
                pinned: mine.source, automatic: inherited.source ?? detectedSource, columns: columns,
                columnDetails: columnDetails,
                likely: likely,
                likelyNotes: likelyAxes.reduce(into: likelyNotes) {
                    $0[$1.name] = UnnamedChannels.note(for: $1, as: role)
                },
                reversedLikely: Set(likelyAxes.filter(\.reversed).map(\.name)),
                reversible: ChannelRole.reversibleAttributes.contains(role),
                isReversed: resolved.reversed == true,
                identifier: "attribute.\(role.identifier).source",
                accessibilityName: role.displayName,
                focus: focus, focusValue: .source(role.identifier),
                write: { column in
                    var mapping = mine
                    // A column chosen by hand is read as it is: a reversal belonged to the last.
                    if mapping.source != column { mapping.reversed = nil }
                    mapping.source = column
                    write(mapping)
                },
                writeLikely: { column, reversed in
                    var mapping = mine
                    mapping.source = column
                    mapping.reversed = reversed ? true : nil
                    write(mapping)
                },
                setReversed: { reversed in
                    var mapping = mine
                    // Off says so only where a level above turned it on; otherwise it is automatic.
                    mapping.reversed = reversed ? true : inherited.reversed == true ? false : nil
                    write(mapping)
                },
                typing: typing.map { typing in { typing(.source(role.identifier), $0) } }
            )
            .frame(width: sourceWidth)
            if role.kind == .state {
                // A state has no unit to be shown in; what it needs is the level at which the
                // channel it is mapped to counts as on. One field, spanning both unit columns.
                thresholdField.frame(width: unitWidth * 2 + columnSpacing)
            } else {
                popUp(.sourceUnit, automatic: "File's unit").frame(width: unitWidth)
                popUp(.displayUnit, automatic: "As read").frame(width: unitWidth)
            }
            rowMenu.frame(width: menuWidth)
        }
        .contextMenu { AttributeRowMenuItems(actions: actions) }
        // One element per row for VoiceOver, named for the attribute, with its controls inside it.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(waiting.map { "\(role.displayName), \($0.reason)" } ?? role.displayName)
    }

    /// Moving the row up and clearing it. Named by its label alone: see `appui.md` on icon-only menus.
    private var rowMenu: some View {
        Menu {
            AttributeRowMenuItems(actions: actions)
        } label: {
            Label("Mapping of \(role.displayName)", systemImage: "ellipsis.circle")
        }
        .labelStyle(.iconOnly)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!actions.canClear)
        .help(
            actions.canClear
                ? "Move what is set here to a wider level, or clear it" : "Nothing is set here for this attribute"
        )
        .accessibilityIdentifier("attribute.\(role.identifier).menu")
    }

    /// The mapping in force and where it comes from, so a row nobody has touched is still worth
    /// reading and a row somebody has is obvious.
    private var summary: String {
        let provenance = chain.provenance(of: role.identifier, showing: fieldsInForce)
        return provenance.map { "\(mappingInForce) · \($0)" } ?? mappingInForce
    }

    /// The parts of the mapping the summary states: what nothing supplies comes from nowhere.
    private var fieldsInForce: [AttributeMappingField] {
        var fields: [AttributeMappingField] = []
        if (resolved.source ?? detectedSource) != nil { fields.append(.source) }
        if role.kind == .state {
            if resolved.threshold != nil { fields.append(.threshold) }
        } else {
            if sourceUnit?.symbol.isEmpty == false { fields.append(.sourceUnit) }
            if resolved.displayUnit != nil { fields.append(.displayUnit) }
        }
        return fields
    }

    private var mappingInForce: String {
        var parts: [String] = []
        // The source in force, however it was arrived at. A row that pins nothing is still being
        // fed by something, and saying so is the point (#196).
        if let source = resolved.source ?? detectedSource { parts.append(source) }
        // Its values turned round (#817): the field shows the column alone.
        if resolved.reversed == true { parts.append("reversed") }
        // A state has no unit to report; what it has is the level it counts as on at.
        if role.kind == .state {
            parts.append(resolved.threshold.map { "on at \($0)" } ?? "on automatically")
            return parts.isEmpty ? "Automatic" : parts.joined(separator: " · ")
        }
        // The effective source unit, so a file that declared one is reported even when no level
        // of the chain has overridden it (#187).
        if let unit = sourceUnit?.symbol, !unit.isEmpty {
            parts.append(resolved.displayUnit.map { "\(unit) → \($0)" } ?? unit)
        } else if let display = resolved.displayUnit {
            parts.append("shown in \(display)")
        }
        return parts.isEmpty ? "Automatic" : parts.joined(separator: " · ")
    }

    /// Every unit the app can read a column as, drawn from the families — so `none` and `count`,
    /// which measure nothing and convert to nothing, are not offered.
    private var unitSymbols: [String] { UnitFamily.allCases.flatMap(\.units).map(\.symbol) }

    /// #89: only the units this attribute can actually be shown in, so nobody is offered bar for
    /// throttle. With no source unit known there is nothing to convert between and the column
    /// offers only *Automatic*.
    private var displayUnitSymbols: [String] { (sourceUnit?.convertibleUnits ?? []).map(\.symbol) }

    /// The level a state attribute's channel counts as on at or above. Left empty it follows the
    /// suggestion an indicator derives from the channel's own range.
    private var thresholdField: some View {
        // A number field, so it commits on Return or on losing focus and parses once: bound to
        // text, `-` on its way to `-5` cleared the threshold and `1500` was four undo steps (#205).
        OptionalNumberField(
            "\(role.displayName), on at or above",
            value: Binding(
                get: { mine.threshold },
                set: { threshold in
                    var mapping = mine
                    mapping.threshold = threshold
                    write(mapping)
                }),
            placeholder: "On above…",
            typing: typing.map { typing in { typing(.threshold(role.identifier), $0) } }
        )
        .focused(focus, equals: .threshold(role.identifier))
        .help("The reading at or above which this counts as on. Left empty, it follows the channel's range.")
        .accessibilityIdentifier("attribute.\(role.identifier).threshold")
    }

    private func options(_ field: AttributeMappingField) -> [String] {
        switch field {
        case .source: columns
        case .sourceUnit: unitSymbols
        case .displayUnit: displayUnitSymbols
        case .threshold: []
        }
    }

    /// One column of the row. The *Automatic* entry names what the levels above decided, which is
    /// both what the row will do and what choosing it again would restore.
    private func popUp(_ field: AttributeMappingField, automatic: String) -> some View {
        let mine = value(of: field, in: mine)
        // For the source unit, "what the level above said" is the file itself when no level spoke.
        // What the level above said, falling back to what the file itself gives — the unit it
        // declared, and the column the importer matched. Without these, *Automatic* is a word
        // rather than an answer.
        let above =
            value(of: field, in: inherited)
            ?? {
                switch field {
                case .sourceUnit: detected.map(\.symbol).flatMap { $0.isEmpty ? nil : $0 }
                case .source: detectedSource
                default: nil
                }
            }()
        let options = options(field)
        return Picker(accessibilityName(of: field), selection: binding(field)) {
            Text(above.map { "Automatic (\($0))" } ?? automatic).tag("")
            if !options.isEmpty {
                Divider()
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
            // A value chosen before this build knew the unit, or naming a column the open file does
            // not have, must stay selectable — otherwise opening the pop-up discards it silently.
            if let mine, !options.contains(mine) {
                Divider()
                Text(mine).tag(mine)
            }
        }
        .labelsHidden()
        .help(
            (field == .sourceUnit ? "The unit the file's numbers are in" : "The unit objects show it in")
                + (above.map {
                    ". Automatic is \($0), \(chain.inheritedOrigin(of: field, for: role.identifier).phrase)"
                }
                    ?? "")
        )
        .accessibilityIdentifier("attribute.\(role.identifier).\(field.rawValue)")
    }

    /// What VoiceOver calls a pop-up whose visible label the header carries: the attribute and the
    /// column, not the codebase's name for the field.
    private func accessibilityName(of field: AttributeMappingField) -> String {
        switch field {
        case .source: "\(role.displayName), source column"
        case .sourceUnit: "\(role.displayName), reads in"
        case .displayUnit: "\(role.displayName), shown in"
        case .threshold: "\(role.displayName), on at or above"
        }
    }

    private func binding(_ field: AttributeMappingField) -> Binding<String> {
        Binding(
            get: { value(of: field, in: mine) ?? "" },
            set: { chosen in
                var mapping = mine
                let value = chosen.isEmpty ? nil : chosen
                switch field {
                case .source: mapping.source = value
                case .sourceUnit: mapping.sourceUnit = value
                case .displayUnit: mapping.displayUnit = value
                case .threshold: mapping.threshold = value.flatMap(Double.init)
                }
                write(mapping)
            })
    }

    private func value(of field: AttributeMappingField, in mapping: AttributeMapping) -> String? {
        switch field {
        case .source: mapping.source
        case .sourceUnit: mapping.sourceUnit
        case .displayUnit: mapping.displayUnit
        case .threshold: mapping.threshold.map { "\($0)" }
        }
    }
}
