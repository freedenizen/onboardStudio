import AppKit
import Observation

/// Which `NumberField`s of a sheet hold something typed and not taken yet (#934). A click on a button leaves the
/// keyboard in the field, so a sheet whose Done acts at once would act on the value from before. The sheet puts
/// one in its environment, and settles it first.
@MainActor @Observable final class FieldTyping {
    private var fields: Set<UUID> = []

    var isTyping: Bool { !fields.isEmpty }

    func set(_ field: UUID, isTyping: Bool) {
        if isTyping { fields.insert(field) } else { fields.remove(field) }
    }

    /// Returns once what was typed has been taken, as when the keyboard leaves the field.
    func settle() async {
        guard isTyping else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        for _ in 0..<50 where isTyping { try? await Task.sleep(for: .milliseconds(10)) }
    }
}
