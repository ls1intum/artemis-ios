//
//  LectureService.swift
//
//
//  Created by Nityananda Zbil on 30.05.24.
//

import Common
import SharedModels

protocol LectureService: Sendable {
    func getLecturesWithSlides(courseId: Int) async -> DataState<[Lecture]>
}

enum LectureServiceFactory {
    static let shared: LectureService = LectureServiceImpl()
}
