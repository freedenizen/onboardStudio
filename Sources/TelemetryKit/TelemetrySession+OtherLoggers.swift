import Foundation

/// The channels a session has from another logger of the same drive (#936): an ECU's oil pressure beside the GPS
/// logger's laps. They are added to a session that has been read and timed, so its laps, sectors, corners and GPS are
/// its own file's whatever another file says.
extension TelemetrySession {
    /// Takes from each of `loggers`, in order, the channels this session does not have, its times moved by `offset`
    /// (`DataAlignment.Result.offset`). Of two that have a channel the first gives it.
    ///
    /// A channel this session's file has, or that was worked out from its positions, is never replaced: a speed from
    /// the GPS stays, whatever the wheels say. The clock, the lap and where the car is are not taken
    /// (`DataAlignment.excludes(_:)`), nor what was worked out from the other file's positions. Readings from outside this
    /// session's time are left out, so it is as long as it was.
    ///
    /// `fields` are the session's calculated fields: those that read such a channel are worked out with it.
    public mutating func join(
        _ loggers: [(session: TelemetrySession, offset: Double)], fields: [CalculatedField] = []
    ) {
        guard let range = timeRange else { return }
        for logger in loggers { take(from: logger.session, offset: logger.offset, within: range) }
        guard !joinedRoles.isEmpty else { return }
        rolesBeforeFields.formUnion(joinedRoles)
        workOutFieldsAgain(fields)
        if !joinedRoles.isDisjoint(with: [.lateralG, .longitudinalG]),
            let gripUsed = GripEnvelope.gripUsedChannel(of: self)
        {
            add(gripUsed)
        }
    }

    private mutating func take(from other: TelemetrySession, offset: Double, within range: ClosedRange<Double>) {
        guard offset.isFinite else { return }
        let lacking = other.orderedChannels.filter { other.offers($0.role) && self[$0.role] == nil }
        var taken: Set<ChannelRole> = []
        for channel in lacking {
            guard let moved = channel.moved(by: offset, within: range) else { continue }
            add(moved)
            recordedUnits[channel.role] = other.recordedUnits[channel.role]
            taken.insert(channel.role)
        }
        joinedRoles.formUnion(taken)
        let mapped = other.importReport.columns.filter { $0.notes.contains(.mapped) }.compactMap(\.role)
        mappedByUser.formUnion(taken.intersection(mapped))
        for (earlier, role) in other.earlierRoles where taken.contains(role) && self[earlier] == nil {
            earlierRoles[earlier] = role
        }
    }

    /// Whether another session may take `role` from this one, as a logger of the same drive.
    func offers(_ role: ChannelRole) -> Bool { !DataAlignment.excludes(role) && !isDerivedFromPositions(role) }

    /// Works out the fields that read a joined channel, or another field that does, in their order.
    private mutating func workOutFieldsAgain(_ fields: [CalculatedField]) {
        var changed = joinedRoles
        for field in fields {
            let reads = (try? Expression(field.expression))?.references ?? []
            let isReached = reads.compactMap { ChannelRole(identifier: $0) }.contains { role in
                self[role].map { changed.contains($0.role) } ?? false
            }
            guard isReached, (try? addCalculatedField(field)) != nil else { continue }
            changed.insert(.aux(field.name))
        }
    }

    /// Whether `role` can be read at each of `times`. A channel of the session's own file always can: it is held at
    /// its first and last readings, as it always was. Another logger may have been switched on late or off early,
    /// and a reading held for the rest of a lap would be taken for what the driver did.
    func covers(_ times: [Double], of role: ChannelRole, tolerance: Double = 1) -> Bool {
        guard let channel = self[role], joinedRoles.contains(channel.role) else { return true }
        guard let first = channel.firstTime, let last = channel.lastTime, let from = times.min(), let to = times.max()
        else { return false }
        return first <= from + tolerance && last >= to - tolerance
    }
}

extension Channel {
    /// The channel with `offset` added to its times and the samples outside `range` left out; `nil` when none is left.
    fileprivate func moved(by offset: Double, within range: ClosedRange<Double>) -> Channel? {
        let times = times.map { $0 + offset }
        let kept = times.indices.filter { range.contains(times[$0]) }
        guard !kept.isEmpty else { return nil }
        return Channel(
            role: role, name: name, unit: unit, times: kept.map { times[$0] }, values: kept.map { values[$0] },
            interpolation: interpolation)
    }
}

extension SessionBuilder.Options {
    /// These options for another logger's file (`isOtherLogger`): without the rows of the mapping that name a column it
    /// does not have. The mapping is the session's, whose rows name columns of either file, and a row for one of the
    /// first file's would otherwise keep this one's own column from the attribute.
    func readable(in table: RawTable) -> SessionBuilder.Options {
        guard isOtherLogger else { return self }
        let names = Set(table.columns.flatMap { [$0.name, $0.earlier?.name] }.compactMap { $0?.lowercased() })
        var options = self
        for (role, column) in sourceColumns where !names.contains(column.lowercased()) {
            options.sourceColumns[role] = nil
            // Said of that column, not of this file's.
            options.sourceUnits[role] = nil
            options.reversedRoles.remove(role)
        }
        return options
    }
}
