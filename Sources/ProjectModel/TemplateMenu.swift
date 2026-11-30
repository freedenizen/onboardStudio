import Foundation

extension DisplayObject {
    /// One line of the Add Object menu: a template, or a submenu of them.
    public struct TemplateMenuEntry: Identifiable, Sendable {
        /// What the line says.
        public let title: String
        /// The template the line adds, by its name in `templates`; `nil` for a submenu.
        public let template: String?
        public let children: [TemplateMenuEntry]
        public var id: String { title }
    }

    /// Templates that share a line of the menu, each under a shorter word inside it. The menu is
    /// as long as a 768-point screen shows without scrolling, so two bars more (#706) are paid for
    /// here: variants of one thing fold into one line.
    static let templateFolds: [(title: String, members: [(template: String, title: String)])] = [
        ("Delta Bar", [("Delta Bar (time)", "Time"), ("Delta Bar (speed)", "Speed")]),
        ("Light", [("ABS Light", "ABS"), ("Traction Light", "Traction"), ("Brake Light", "Brake")]),
    ]

    /// The Add Object menu: every template in order, a fold standing where its first member did.
    public static let templateMenu: [TemplateMenuEntry] = {
        var entries: [TemplateMenuEntry] = []
        for template in templates {
            guard let fold = templateFolds.first(where: { $0.members.contains { $0.template == template.name } })
            else {
                entries.append(TemplateMenuEntry(title: template.name, template: template.name, children: []))
                continue
            }
            guard fold.members.first?.template == template.name else { continue }
            let children = fold.members.map { TemplateMenuEntry(title: $0.title, template: $0.template, children: []) }
            entries.append(TemplateMenuEntry(title: fold.title, template: nil, children: children))
        }
        return entries
    }()

    /// The template called `name`.
    public static func template(named name: String) -> DisplayObjectKind? {
        templates.first { $0.name == name }?.kind
    }

    /// Templates whose object is called by the template's own name rather than by its kind's:
    /// two bars in the sidebar both called Bar would not say which is the brake (#706).
    public static let templatesNamingTheirObject: Set<String> = ["Throttle Bar", "Brake Bar"]
}

extension BarParams {
    /// What a bar reads in place of the channel it names when the file has not that one, in
    /// order: a brake is recorded as a position or a switch by one logger and as a pressure by
    /// another (#706), and which is the file's to say.
    static let standIns: [String: [String]] = ["brake": ["brakePressureFront", "brakePressureRear"]]

    /// And failing those, a channel the logger named for the same thing and nobody has mapped: one
    /// of whose words is the first, and none of whose words is among the rest — a disc's
    /// temperature and the balance between the axles are named for the brake and are not the pedal.
    static let standInWords: [String: (word: String, without: Set<String>)] = [
        "brake": ("brake", ["temp", "temperature", "bias", "balance", "wear", "light", "fluid", "disc", "pad"])
    ]

    /// The same bar on the channel this data has for what it shows. A bar whose channel is in the
    /// data, or that has no stand-in there either, is returned as it is.
    public func adapted(to channels: [ChannelSummary]) -> BarParams {
        guard !channels.contains(where: { $0.identifier == channel }) else { return self }
        func words(_ text: String) -> Set<String> {
            Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        }
        let known = Self.standIns[channel]?.first { other in channels.contains { $0.identifier == other } }
        let named = Self.standInWords[channel].flatMap { rule in
            channels.first { candidate in
                let all = words(candidate.identifier).union(words(candidate.name))
                return all.contains(rule.word) && all.isDisjoint(with: rule.without)
            }?.identifier
        }
        guard let found = known ?? named else { return self }
        var result = self
        result.channel = found
        return result
    }
}
