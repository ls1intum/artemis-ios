import Common
import SharedModels
import SwiftUI
import SwiftyBeaver

@MainActor
@Observable
public class NavigationController {

    public var outerPath: NavigationPath
    public var selectedCourse: CoursePath?
    public var lectureMediaPath: [LectureMediaPath] = [] {
        didSet {
            // Closing lecture media uncovers the conversation below it, which then is on screen again.
            if lectureMediaPath.isEmpty && !oldValue.isEmpty {
                visibilityRevision += 1
            }
        }
    }
    public var tabPath: NavigationPath
    public var selectedPath: (any Hashable)?
    /// The thread of a link whose conversation is not on screen yet. SwiftUI drops a thread that is pushed before, so
    /// the conversation opens it with ``openPendingThread()`` once it appears.
    public private(set) var pendingThread: ThreadPath?

    public var courseTab = TabIdentifier.exercise

    public var showDeeplinkNotSupported = false

    public var notSupportedUrl: URL?

    /// A link of another server that the user opened from outside the app.
    public var otherServerLink: OtherServerLink?

    /// The conversations and threads on screen in an active scene, keyed by the view that reports them. Views report
    /// themselves because `selectedPath` stays set while its conversation is covered, on another tab or in the background.
    @ObservationIgnored private(set) var visibleCommunications: [UUID: VisibleCommunication] = [:]
    /// Changes whenever a conversation or thread comes into view, also when the user returns to the app or closes
    /// lecture media, so that its messages can be marked as read.
    public private(set) var visibilityRevision = 0

    public init() {
        self.outerPath = NavigationPath()
        self.tabPath = NavigationPath()

        DeeplinkHandler.shared.setup(navigationController: self)
    }

    /// Converts ``selectedPath`` into a `Binding` for use in a List Selection.
    /// Usage:
    /// ```swift
    /// private var selectedConversation: Binding<ConversationPath?> {
    ///     navController.selectedPathBinding()
    /// }
    /// …
    /// List(selection: selectedConversation, …)
    /// ```
    public func selectedPathBinding<T: Hashable>() -> Binding<T?> {
        Binding {
            self.selectedPath as? T
        } set: { newValue in
            self.selectedPath = newValue
        }
    }
}

public extension NavigationController {
    func popToRoot() {
        lectureMediaPath = []
        outerPath = NavigationPath()
        tabPath = NavigationPath()
        selectedCourse = nil
        selectedPath = nil
        pendingThread = nil
    }

    func goToCourse(id: Int) {
        // A later navigation replaces a thread that was not opened yet.
        pendingThread = nil
        if let currentCourseId = selectedCourse?.id, currentCourseId == id {
            // Keeps the open course instead of loading it again, but nothing may cover the target.
            outerPath = NavigationPath()
            lectureMediaPath = []
            return
        }

        popToRoot()

        selectedCourse = CoursePath(id: id)
        log.debug("CoursePath was appended to queue")
    }

    func goToExercise(courseId: Int, exerciseId: Int) {
        goToCourse(id: courseId)
        lectureMediaPath = []
        courseTab = .exercise
        tabPath = NavigationPath()
        selectedPath = ExercisePath(id: exerciseId, coursePath: CoursePath(id: courseId))
        log.debug("ExercisePath was appended to queue")
    }

    func goToLecture(courseId: Int, lectureId: Int, target: LectureMediaTarget? = nil) {
        if let target {
            openLectureMedia(courseId: courseId, lectureId: lectureId, target: target)
            return
        }
        goToCourse(id: courseId)
        lectureMediaPath = []
        courseTab = .lecture
        tabPath = NavigationPath()
        selectedPath = LecturePath(id: lectureId, coursePath: CoursePath(id: courseId))
        log.debug("LecturePath was appended to queue")
    }

    /// Keeps the originating course tab and detail stack intact for native Back.
    func openLectureMedia(courseId: Int, lectureId: Int, target: LectureMediaTarget? = nil) {
        if selectedCourse?.id != courseId {
            goToLecture(courseId: courseId, lectureId: lectureId)
        }
        lectureMediaPath = [LectureMediaPath(courseId: courseId, lectureId: lectureId, target: target)]
    }

    func goToIrisSession(courseId: Int, sessionId: Int, defaultInput: String = "", contextSource: IrisContextSource? = nil) {
        lectureMediaPath = []
        goToCourse(id: courseId)
        courseTab = .iris
        selectedPath = IrisSessionPath(sessionId: sessionId,
                                       defaultInput: defaultInput,
                                       contextSource: contextSource,
                                       coursePath: selectedCourse ?? CoursePath(id: courseId))
        tabPath = NavigationPath()
    }

    func openNewIrisChat(courseId: Int, inputText: String) {
        lectureMediaPath = []
        goToCourse(id: courseId)
        courseTab = .iris
        selectedPath = IrisStartChatPath(inputText: inputText, coursePath: selectedCourse ?? CoursePath(id: courseId))
        tabPath = NavigationPath()
    }

    /// Opens the Iris tab without selecting a session, e.g. to let the user pick
    /// their AI experience before a session is created.
    func goToIris(courseId: Int) {
        lectureMediaPath = []
        goToCourse(id: courseId)
        courseTab = .iris
        selectedPath = nil
        tabPath = NavigationPath()
    }

    func setTab(identifier: TabIdentifier) {
        lectureMediaPath = []
        courseTab = identifier
    }

    func goToCourseConversations(courseId: Int) {
        lectureMediaPath = []
        courseTab = .communication
        goToCourse(id: courseId)
    }

    func goToCourseConversation(courseId: Int, conversationId: Int64) {
        goToCourseConversations(courseId: courseId)
        selectedPath = ConversationPath(id: conversationId, coursePath: CoursePath(id: courseId))
        tabPath = NavigationPath()
    }

    func goToCourseConversation(courseId: Int, conversation: Conversation) {
        goToCourseConversations(courseId: courseId)
        selectedPath = ConversationPath(conversation: conversation, coursePath: CoursePath(id: courseId))
        tabPath = NavigationPath()
    }

    /// Closes the open conversation and what was opened from it, for example after the user left it, so that no screen
    /// shows a conversation the user no longer belongs to. The course and its tab stay open.
    func closeConversation() {
        pendingThread = nil
        selectedPath = nil
        tabPath = NavigationPath()
    }

    /// Opens the conversation of `thread`, and the thread above it as soon as the conversation is on screen.
    func goToCourseConversation(thread: ThreadPath) {
        goToCourseConversation(courseId: thread.coursePath.id, conversationId: thread.conversation.id)
        pendingThread = thread
    }

    /// Opens the thread of a link. Called by the conversation on screen.
    func openPendingThread() {
        guard let thread = pendingThread, (selectedPath as? ConversationPath)?.id == thread.conversation.id else {
            return
        }
        pendingThread = nil
        tabPath.append(thread)
    }

    func goToThread(for messageId: Int64, in conversation: Conversation, courseId: Int) {
        tabPath.append(ThreadPath(postId: messageId, conversation: conversation, coursePath: CoursePath(id: courseId)))
    }

    func showDeeplinkNotSupported(url: URL) {
        notSupportedUrl = url
        showDeeplinkNotSupported = true
    }

    func showOtherServerLink(url: URL, serverURL: URL?) {
        otherServerLink = OtherServerLink(url: url,
                                          linkHost: url.host() ?? url.absoluteString,
                                          serverHost: serverURL?.host() ?? "")
    }

    /// For the `isPresented` binding of the alert that shows ``otherServerLink``.
    var isShowingOtherServerLink: Bool {
        get {
            otherServerLink != nil
        }
        set {
            if !newValue {
                otherServerLink = nil
            }
        }
    }
}

extension NavigationController {
    /// Counts `communication` as visible until the calling task is cancelled.
    func show(_ communication: VisibleCommunication) async {
        let token = UUID()
        visibleCommunications[token] = communication
        visibilityRevision += 1
        // A stream that never yields ends only when the task is cancelled, which `.task` does when the view disappears.
        let (untilCancelled, continuation) = AsyncStream<Never>.makeStream()
        for await _ in untilCancelled {}
        continuation.finish()
        visibleCommunications[token] = nil
    }

    /// Whether the user reads the conversation: it or one of its threads is on screen, as in the web client.
    public func isReading(conversationId: Int64) -> Bool {
        lectureMediaPath.isEmpty && visibleCommunications.values.contains { $0.conversationId == conversationId }
    }

    func isShowing(_ communication: VisibleCommunication) -> Bool {
        // Lecture media opened from a message covers the whole course, but the conversation below keeps running.
        lectureMediaPath.isEmpty && visibleCommunications.values.contains(communication)
    }
}

public extension NavigationController {
    struct OtherServerLink: Equatable {
        public let url: URL
        public let linkHost: String
        public let serverHost: String
    }
}
