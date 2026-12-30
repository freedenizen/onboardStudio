import ProjectModel
import SwiftUI

/// The course a session in runs was driven on (#552), as a row of the detail's grid: its name,
/// renamed for every session of the course, and a menu to put a wrong match right — the session
/// is on the same course as another the logbook has, or on a course of its own.
struct SessionCourseField: View {
    let entry: LogbookEntry
    let course: CourseTag
    /// The logbook's other courses, those at the session's venue first.
    let otherCourses: [CourseTag]
    let rename: (String) -> Void
    let join: (CourseTag) -> Void
    let separate: () -> Void
    @State private var name = ""
    /// How many times the field took words nobody typed in it, for `fieldUndo`.
    @State private var taken = 0
    @FocusState private var focused: Bool

    var body: some View {
        GridRow {
            Text("Course").foregroundStyle(.secondary)
            HStack(spacing: 4) {
                TextField("Course", text: $name, prompt: Text("Name this course")).labelsHidden()
                    // A hidden label is not read out, so the field says what it is itself (#673).
                    .accessibilityLabel("Course")
                    .focused($focused)
                    .onSubmit(commit)
                    .fieldUndo(taken: taken)
                    .onAppear(perform: load)
                    .onChange(of: course) { load() }
                    .onChange(of: focused) { old, new in if old, !new { commit() } }
                    // Another session chosen: to this session's course, not the next's (#758).
                    .onDisappear(perform: commit)
                    .accessibilityIdentifier("logbook.detail.course")
                    .help("Renames the course for every session driven on it")
                Menu {
                    if !otherCourses.isEmpty {
                        Menu("Same Course as") {
                            ForEach(otherCourses, id: \.id) { other in
                                Button(other.name) { join(other) }
                            }
                        }
                    }
                    Button("New Course", action: separate)
                } label: {
                    Label("Change Course", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                .labelStyle(.iconOnly).fixedSize()
                .help("Put this session on another course, or on a course of its own")
                .accessibilityIdentifier("logbook.detail.course.change")
            }
        }
    }

    private func load() {
        name = course.name
        taken += 1
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            load()
            return
        }
        if trimmed != course.name { rename(trimmed) }
    }
}
