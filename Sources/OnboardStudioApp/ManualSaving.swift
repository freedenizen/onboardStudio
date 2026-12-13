import AppKit
import ObjectiveC

/// Projects are saved when the user saves them, and not before.
///
/// SwiftUI's `DocumentGroup` autosaves in place: every edit is written into the project file a
/// few seconds later, so there is no way to try something and walk away from it. AppKit's other
/// mode keeps the edits in a separate autosave file — enough to bring them back after a crash —
/// and leaves the project file as it was last saved until **File ▸ Save**; closing a window with
/// changes asks whether to save them. `DocumentGroup` offers no switch for it, so the document
/// classes SwiftUI registers are told to answer `autosavesInPlace` with `false` (#300).
enum ManualSaving {
    /// Idempotent. Call as soon as the document classes are registered, before any document opens.
    @MainActor
    static func install() {
        // Out of place, AppKit autosaves only on a timer, and the timer is off until given a period.
        if NSDocumentController.shared.autosavingDelay == 0 { NSDocumentController.shared.autosavingDelay = 5 }
        for name in NSDocumentController.shared.documentClassNames {
            // The registered class is generated at run time; the documents report SwiftUI's own
            // class above it, and AppKit asks one or the other depending on the path, so every
            // class up to NSDocument has to give the same answer.
            var current: AnyClass? = NSClassFromString(name)
            while let documentClass = current, documentClass != NSDocument.self {
                if let metaclass = object_getClass(documentClass) {
                    let answer: @convention(block) (AnyObject) -> Bool = { _ in false }
                    class_replaceMethod(
                        metaclass, #selector(getter: NSDocument.autosavesInPlace), imp_implementationWithBlock(answer),
                        "B@:")
                }
                current = class_getSuperclass(documentClass)
            }
        }
        OneWindowAfterACrash.install()
    }
}

/// After a crash, a project with unsaved edits comes back once, with them (#825).
///
/// Two parts of AppKit reopen it at the next launch, and neither looks for the other. Window
/// restoration reopens the window as AppKit last kept it, which it does when the app stops being
/// active — and does not do again when the autosave copy is written. An edit made after the user
/// last turned to another app is therefore restored from the project file, without the edit. Then
/// AppKit reopens every document that had autosaved edits, from its *(Autosaved)* copy: a second
/// window of the same file, with the edit. Measured on macOS 26.7: `+restoreWindowWithIdentifier:`
/// → `reopenDocument(for: file, withContentsOf: file)`, then `_autoreopenDocumentsFromRecords:` →
/// `reopenDocument(for: file, withContentsOf: "… (Autosaved)")`.
///
/// So when a document is reopened from other contents than its file, a window of the same file
/// already open from the file itself, untouched, is the stale one: it is closed once the document
/// with the edits has opened, and not before, so a copy that cannot be read loses nothing.
enum OneWindowAfterACrash {
    private typealias Completion = @convention(block) (NSDocument?, Bool, NSError?) -> Void
    private typealias Reopen =
        @convention(c) (NSDocumentController, Selector, NSURL?, NSURL, Bool, @escaping Completion) -> Void

    @MainActor private static var installed = false

    /// Idempotent; on SwiftUI's document controller, whose class is made at run time.
    @MainActor
    static func install() {
        guard !installed, let controllerClass = object_getClass(NSDocumentController.shared) else { return }
        let selector = #selector(NSDocumentController.reopenDocument(for:withContentsOf:display:completionHandler:))
        guard let method = class_getInstanceMethod(controllerClass, selector) else { return }
        installed = true
        let original = unsafeBitCast(method_getImplementation(method), to: Reopen.self)
        let reopen:
            @convention(block) @Sendable (NSDocumentController, NSURL?, NSURL, Bool, @escaping Completion) -> Void = {
                controller, url, contents, display, completion in
                // Reopened from other contents than its file — its autosaved copy, or a project
                // never saved — is a project brought back with the changes it had (#845).
                if Thread.isMainThread, url.map({ !sameFile($0 as URL, contents as URL) }) ?? true {
                    MainActor.assumeIsolated { BroughtBack.expect(contents as URL) }
                }
                guard Thread.isMainThread, let url = url as URL?, !sameFile(url, contents as URL) else {
                    return original(controller, selector, url, contents, display, completion)
                }
                let stale = MainActor.assumeIsolated {
                    controller.documents.first { document in
                        guard let fileURL = document.fileURL else { return false }
                        return sameFile(fileURL, url) && !document.isDocumentEdited
                            && document.autosavedContentsFileURL == nil
                    }
                }
                guard let stale else {
                    return original(controller, selector, url as NSURL, contents, display, completion)
                }
                original(controller, selector, url as NSURL, contents, display) { document, alreadyOpen, error in
                    if let document, document !== stale, Thread.isMainThread {
                        MainActor.assumeIsolated { stale.close() }
                    }
                    completion(document, alreadyOpen, error)
                }
            }
        // `class_replaceMethod`, not `method_setImplementation`: when the class only inherits the
        // method, NSDocumentController's own stays as it is for every other class.
        class_replaceMethod(
            controllerClass, selector, imp_implementationWithBlock(reopen), method_getTypeEncoding(method))
    }

    /// The same file, however the URL reached it: restoration resolves `/private/var`, a path
    /// typed or chosen may not.
    nonisolated private static func sameFile(_ first: URL, _ second: URL) -> Bool {
        let key = URLResourceKey.fileResourceIdentifierKey
        if let one = try? first.resourceValues(forKeys: [key]).fileResourceIdentifier,
            let other = try? second.resourceValues(forKeys: [key]).fileResourceIdentifier
        {
            return one.isEqual(other)
        }
        return first.standardizedFileURL.resolvingSymlinksInPath()
            == second.standardizedFileURL.resolvingSymlinksInPath()
    }
}

/// The projects AppKit is reopening from an autosaved copy after the app ended (#845), by that
/// copy, for the status line of the window each opens in to say so once.
///
/// Only a reopening passes through `OneWindowAfterACrash`'s hook, which notes them: a project
/// opened from its file, File ▸ Duplicate and a new project never do. A document's autosaved
/// copy alone cannot tell them apart, since AppKit records the contents a reopened document was
/// read from as its autosaved copy even when they are its own file, and makes a duplicate the
/// same way.
@MainActor
enum BroughtBack {
    private static var expected: Set<URL> = []

    static func expect(_ contents: URL) { expected.insert(contents.standardizedFileURL) }

    /// Whether a document read from `contents` was being brought back; `true` once only.
    static func take(_ contents: URL?) -> Bool {
        guard let contents else { return false }
        return expected.remove(contents.standardizedFileURL) != nil
    }
}
