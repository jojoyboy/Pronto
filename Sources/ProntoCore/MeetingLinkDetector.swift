import Foundation

public struct MeetingLink: Equatable, Sendable {
    public var provider: String
    public var url: URL

    public init(provider: String, url: URL) {
        self.provider = provider
        self.url = url
    }

    public var buttonTitle: String {
        "Join \(provider)"
    }
}

public enum MeetingLinkDetector {
    private static let patterns: [(provider: String, regex: NSRegularExpression)] = {
        let specs: [(String, String)] = [
            ("Zoom", #"https?://(?:[a-z0-9-]+\.)?zoom\.us/[jw]/[^\s<>")'\]]+"#),
            ("Zoom", #"zoommtg://[^\s<>")'\]]+"#),
            ("Meet", #"https?://meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}(?:\?[^\s<>")'\]]*)?"#),
            ("Teams", #"https?://teams\.(?:microsoft|live)\.com/l/meetup-join/[^\s<>")'\]]+"#),
            ("Webex", #"https?://(?:[a-z0-9-]+\.)?webex\.com/(?:meet|join)/[^\s<>")'\]]+"#),
            ("FaceTime", #"https?://facetime\.apple\.com/join[^\s<>")'\]]+"#),
            ("Whereby", #"https?://whereby\.com/[^\s<>")'\]]+"#),
            ("Jitsi", #"https?://meet\.jit\.si/[^\s<>")'\]]+"#),
            ("Around", #"https?://(?:meet\.)?around\.co/[^\s<>")'\]]+"#),
            ("Slack", #"https?://app\.slack\.com/huddle/[^\s<>")'\]]+"#)
        ]
        return specs.compactMap { provider, pattern in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return nil
            }
            return (provider, regex)
        }
    }()

    public static func detect(url: URL?, location: String?, notes: String?) -> MeetingLink? {
        let candidates = [url?.absoluteString, location, notes].compactMap { $0 }
        for text in candidates where !text.isEmpty {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for (provider, regex) in patterns {
                if let match = regex.firstMatch(in: text, options: [], range: range),
                   let swiftRange = Range(match.range, in: text) {
                    let raw = String(text[swiftRange]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:)"))
                    if let parsed = URL(string: raw) {
                        return MeetingLink(provider: provider, url: parsed)
                    }
                }
            }
        }
        return nil
    }

    /// Parses attachment links stored in notes under a `Docs:` section or iCloud Drive share URLs.
    public static func extractAttachments(from notes: String?) -> [AttachmentRef] {
        guard let notes, !notes.isEmpty else { return [] }
        var results: [AttachmentRef] = []
        var seen = Set<String>()

        let lines = notes.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
                continue
            }
            let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            let matches = detector.matches(in: trimmed, options: [], range: nsRange)
            for match in matches {
                guard let url = match.url, !seen.contains(url.absoluteString) else { continue }
                let host = url.host?.lowercased() ?? ""
                let isAttachmentLine = trimmed.lowercased().contains(".pdf")
                    || trimmed.lowercased().contains(".png")
                    || trimmed.lowercased().contains(".jpg")
                    || trimmed.lowercased().contains(".docx")
                    || trimmed.lowercased().contains(".xlsx")
                    || host.contains("icloud.com")
                    || url.isFileURL
                guard isAttachmentLine else { continue }
                seen.insert(url.absoluteString)

                var label = url.lastPathComponent
                if let colonIdx = trimmed.firstIndex(of: ":"),
                   let range = Range(match.range, in: trimmed),
                   colonIdx < range.lowerBound {
                    let prefix = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
                    if !prefix.isEmpty, prefix.lowercased() != "docs" {
                        label = prefix
                    }
                }
                if label.isEmpty || label == "/" {
                    label = host.contains("icloud.com") ? "iCloud Document" : url.absoluteString
                }
                results.append(AttachmentRef(title: label, url: url))
            }
        }
        return results
    }
}
