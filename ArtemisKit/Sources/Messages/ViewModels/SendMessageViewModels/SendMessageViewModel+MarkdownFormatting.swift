//
//  SendMessageViewModel+MarkdownFormatting.swift.swift
//  ArtemisKit
//
//  Created by Eylul Naz Can on 28.02.2025.
//

import Common
import Foundation
import SharedModels
import SwiftUI
import SwiftyBeaver

extension SendMessageViewModel {

    func didTapLinkButton() {
        guard editor.canSetLink else { return }
        showsLinkEditor = true
    }

    func didTapAtButton() {
        guard !editor.hasUnsupportedContent else { return }
        isMemberPickerSuppressed = false
        editor.beginCompletion("@")
    }

    func didTapNumberButton() {
        guard !editor.hasUnsupportedContent else { return }
        isChannelPickerSuppressed = false
        editor.beginCompletion("#")
    }

    func searchChannel() -> Substring? {
        guard let completion = editor.completion, completion.trigger == "#" else { return nil }
        return Substring(completion.query)
    }

    func replace(channel: ChannelIdAndNameDTO) {
        guard let completion = editor.completion, completion.trigger == "#" else { return }
        editor.insertMarkup("[channel]\(channel.name)(\(channel.id))[/channel]", replacing: completion.range)
    }

    func searchMember() -> Substring? {
        guard let completion = editor.completion, completion.trigger == "@" else { return nil }
        return Substring(completion.query)
    }

    func replace(member: UserNameAndLoginDTO) {
        guard let completion = editor.completion, completion.trigger == "@", let name = member.name, let login = member.login else { return }
        editor.insertMarkup("[user]\(name)(\(login))[/user]", replacing: completion.range)
    }

    // MARK: File uploads

    func insertFileMention(path: String, fileName: String) {
        editor.insertMarkup(MessageEditorCodec.encode([MessageEditorSpan(text: fileName, link: path)]))
    }

    func insertImageMention(path: String, image: UIImage? = nil) {
        guard !editor.hasUnsupportedContent else { return }
        editor.insertMarkup("![image](\(path))")

        // Save uploaded image locally for showing attachment preview
        if let image {
            uploadedImages[path] = image
        }
    }

    func removeImage(name: String, path: String) {
        editor.removeMarkup("![\(name)](\(path))")
    }

    var mentionedImages: [(name: String, path: String, image: UIImage)] {
        guard !editor.hasUnsupportedContent else { return [] }
        let pattern = #"\!\[([^\]]+)\]\(([^\)]+)\)"#
        var results = [(String, String, UIImage)]()

        do {
            let regex = try NSRegularExpression(pattern: pattern, options: [])
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))

            for match in matches {
                if let nameRange = Range(match.range(at: 1), in: text),
                   let pathRange = Range(match.range(at: 2), in: text) {
                    let name = String(text[nameRange])
                    let path = String(text[pathRange])
                    if let image = uploadedImages[path] {
                        results.append((name, path, image))
                    }
                }
            }
        } catch {
            log.error(error)
        }
        return results
    }
}
