//
//  LectureDetailView.swift
//  
//
//  Created by Sven Andabaka on 30.04.23.
//

import SwiftUI
import Common
import SharedModels
import ArtemisMarkdown
import DesignLibrary
import Iris
import Navigation
import Extensions

public struct LectureDetailView: View {

    @Environment(\.availableTabs) private var tabs
    @Environment(NavigationController.self) private var navigationController
    @LazyViewModel private var viewModel: LectureDetailViewModel
    private let target: LectureMediaTarget?

    public init(course: CourseForOverviewDTO, lectureId: Int, target: LectureMediaTarget? = nil) {
        self.target = target
        self._viewModel = LazyViewModel(wrappedValue: LectureDetailViewModel(course: course, lectureId: lectureId))
    }

    public init(courseId: Int, lectureId: Int, target: LectureMediaTarget? = nil) {
        self.target = target
        self._viewModel = LazyViewModel(wrappedValue: LectureDetailViewModel(courseId: courseId, lectureId: lectureId))
    }

    init(viewModel: LectureDetailViewModel, target: LectureMediaTarget?) {
        self.target = target
        self._viewModel = LazyViewModel(wrappedValue: viewModel)
    }

    public var body: some View {
        DataStateView(data: $viewModel.lecture,
                      retryHandler: { await viewModel.loadLecture() }) { lecture in
            ScrollView {
                VStack(alignment: .leading, spacing: .l) {
                    if viewModel.showsOverview(of: lecture, offersIris: tabs.iris) {
                        Text(.overview)
                            .font(.title2).bold()

                        if tabs.iris {
                            AskIrisButton(courseId: viewModel.courseId, lecture: lecture)
                        }

                        if let startDate = lecture.startDate {
                            Text(.date)
                                .font(.headline)
                            HStack(spacing: 0) {
                                Text("\(startDate.shortDateAndTime)")
                                if let endDate = lecture.endDate {
                                    Text(" - \(endDate.shortDateAndTime)")
                                }
                            }
                        }

                        if let description = lecture.description {
                            Text(.description)
                                .font(.headline)
                            ArtemisMarkdownView(string: description)
                        }

                        if let channel = viewModel.channel.value {
                            Text(.communication)
                                .font(.headline)
                            ChannelCell(courseId: viewModel.courseId, channel: channel)
                        }
                    }

                    if let lectureUnits = lecture.lectureUnits {
                        HStack {
                            Text(.lectureUnits)
                                .font(.title2).bold()
                            if viewModel.shouldShowDownloadCompletePDFButton {
                                CompletePdfDownloadButton(viewModel: viewModel)
                            }
                        }

                        ForEach(lectureUnits, id: \.id) { lectureUnit in
                            LectureUnitCell(viewModel: viewModel, lectureUnit: lectureUnit)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.l)
            }
            .onChange(of: viewModel.course.value, initial: true) { _, newValue in
                if newValue != nil {
                    Task {
                        await viewModel.loadAssociatedChannel()
                    }
                }
            }
        }
        .navigationTitle(viewModel.lecture.value?.title ?? String(localized: .loading))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                WebLinkShareButton(link: viewModel.webLink)
            }
        }
        .task(id: target) {
            viewModel.configureTarget(target)
            await viewModel.loadLecture()
        }
        .onChange(of: viewModel.targetPresentation?.id, initial: true) {
            guard let presentation = viewModel.targetPresentation, let target = presentation.target else { return }
            navigationController.openLectureMedia(courseId: viewModel.courseId, lectureId: viewModel.lectureId, target: target)
            viewModel.targetPresentation = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .lectureUnitCompletionDidChange)) { event in
            guard event.userInfo?["courseId"] as? Int == viewModel.courseId,
                  event.userInfo?["lectureId"] as? Int == viewModel.lectureId else { return }
            Task { await viewModel.loadLecture() }
        }
        .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
    }
}

struct CompletePdfDownloadButton: View {
    @Environment(NavigationController.self) private var navigationController
    @Bindable var viewModel: LectureDetailViewModel

    var body: some View {
        Button(.downloadCompletePdf) {
            navigationController.openLectureMedia(courseId: viewModel.courseId, lectureId: viewModel.lectureId)
        }
        .buttonStyle(ArtemisButton())
    }
}

private struct ChannelCell: View {

    @Environment(NavigationController.self) var navigationController
    let courseId: Int
    let channel: Channel

    var body: some View {
        Button {
            navigationController.outerPath = NavigationPath()
            navigationController.tabPath.append(ConversationPath(id: channel.id, coursePath: CoursePath(id: courseId)))
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: .l) {
                    Label {
                        let name = channel.conversationName
                        let displayName = name
                            .suffix(name.starts(with: "lecture-") ? name.count - 8 : name.count)
                        Text(String(displayName))
                    } icon: {
                        channel.icon?
                            .scaledToFit()
                            .frame(height: 22)
                    }
                    .font(.title3)

                    if let description = channel.description {
                        Text(description)
                    }
                }
                .foregroundColor(Color.Artemis.primaryLabel)
                Spacer()
                Image(systemName: "chevron.forward")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.l)
            .cardModifier(backgroundColor: .Artemis.exerciseCardBackgroundColor, cornerRadius: .m)
        }
    }
}

private struct LectureUnitCell: View {

    @Bindable var viewModel: LectureDetailViewModel

    let lectureUnit: LectureUnit

    var body: some View {
        Group {
            switch lectureUnit {
            case .exercise(let lectureUnit):
                if let exercise = lectureUnit.exercise,
                   let course = viewModel.course.value {
                    ExerciseListCell(course: course, exercise: exercise)
                } else {
                    Text(.exerciseCouldNotBeLoaded)
                        .artemisStyleCard()
                }
            case .unknown:
                EmptyView()
            default:
                BaseLectureUnitCell(viewModel: viewModel, lectureUnit: lectureUnit)
            }
        }
    }
}

struct BaseLectureUnitCell: View {

    @Bindable var viewModel: LectureDetailViewModel

    let lectureUnit: LectureUnit

    @State private var isLoading = false
    @Environment(NavigationController.self) private var navigationController

    private var isCompleted: Binding<Bool> {
        Binding(get: {
            viewModel.isCompleted(unitId: lectureUnit.id)
        }, set: { completed in
            isLoading = true
            Task {
                await viewModel.updateLectureUnitCompletion(lectureUnit: lectureUnit, completed: completed)
                isLoading = false
            }
        })
    }

    var body: some View {
        HStack(spacing: .l) {
            lectureUnit.baseUnit.image
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundColor(Color.Artemis.primaryLabel)
                .frame(width: .smallImage)

            Text(lectureUnit.baseUnit.name ?? "")
                .font(.title3)

            Spacer(minLength: 0)

            if !(lectureUnit.baseUnit.visibleToStudents ?? false) {
                Chip(text: String(localized: .notReleased), backgroundColor: .Artemis.badgeWarningColor)
            } else {
                if isLoading {
                    ProgressView()
                } else {
                    RoundGreenCheckbox(isChecked: isCompleted)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.l)
        .cardModifier(backgroundColor: .Artemis.exerciseCardBackgroundColor, cornerRadius: .m)
        .onTapGesture {
            navigationController.openLectureMedia(courseId: viewModel.courseId, lectureId: viewModel.lectureId,
                                                  target: LectureMediaTarget(unitId: lectureUnit.id))
        }
    }
}

struct TextUnitContent: View {

    let textUnit: TextUnit

    var body: some View {
        ScrollView {
            ArtemisMarkdownView(string: textUnit.content ?? "")
                .padding(.horizontal)
        }
    }
}

struct OnlineUnitContent: View {

    let onlineUnit: OnlineUnit

    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                if let description = onlineUnit.description {
                    Text(.description)
                        .font(.headline)
                    Text(description)
                }
                if let source = onlineUnit.source, let url = URL(string: source) {
                    Link(String(localized: .openLink), destination: url)
                        .buttonStyle(ArtemisButton())
                } else {
                    Text(.linkCouldNotBeLoaded)
                        .foregroundColor(.red)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.l)
        }
    }
}

struct RoundGreenCheckbox: View {
    @Binding var isChecked: Bool

    var body: some View {
        Button {
            isChecked.toggle()
        } label: {
            ZStack {
                Circle()
                    .fill(isChecked ? Color.green : Color.gray)
                    .frame(width: 24, height: 24)
                    .overlay(
                        Circle()
                            .stroke(isChecked ? Color.green : Color.gray, lineWidth: 2)
                    )

                if isChecked {
                    Image(systemName: "checkmark")
                        .resizable()
                        .scaledToFit()
                        .foregroundColor(.white)
                        .frame(width: 12, height: 12)
                }
            }
            .frame(width: .buttonMinSize, height: .buttonMinSize)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(.lectureUnitCompletion))
        .accessibilityValue(isChecked ? Text(.lectureUnitCompleted) : Text(.lectureUnitNotCompleted))
        .accessibilityAddTraits(.isToggle)
        // The tap target reaches into the padding of the row, so that it does not make the row higher.
        .padding(-.m)
        .animation(.easeInOut, value: isChecked)
    }
}

struct LectureUnitPresentation: Identifiable {
    let unit: LectureUnit
    var target: LectureMediaTarget?
    var studentVersion: String?
    var id: Int64 { unit.id }
}

struct LectureUnitContent: View {
    let unit: LectureUnit
    let identity: String
    var explicitPage: Int?
    var originalSlideNumber: Int?
    var visibleSlideNumbers: [Int]?
    var studentVersion: String?
    var refreshSlide: (() async -> DataState<LectureSlideAccess>)?
    var preferredMedia: LectureMediaTarget.Media?

    var body: some View {
        switch unit {
        case .attachmentVideo(let attachment):
            AttachmentUnitContent(
                attachmentUnit: attachment,
                identity: identity,
                explicitPage: explicitPage,
                originalSlideNumber: originalSlideNumber,
                visibleSlideNumbers: visibleSlideNumbers,
                studentVersion: studentVersion,
                refreshSlide: refreshSlide,
                preferredMedia: preferredMedia
            )
        case .text(let text): TextUnitContent(textUnit: text)
        case .online(let online): OnlineUnitContent(onlineUnit: online)
        case .unknown, .exercise:
            ContentUnavailableView(String(localized: .lectureUnitUnavailable), systemImage: "doc.questionmark")
        }
    }
}
