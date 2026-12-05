import Foundation
import Vision
import CoreGraphics

public enum ScreenshotEventParser {
    /// Reads text and QR codes from an image completely on-device using Vision,
    /// then produces a `ParsedQuickAdd` ready for review or immediate creation.
    public static func parse(
        image: CGImage,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) async -> ParsedQuickAdd? {
        let recognizedLines = await recognizeText(in: image)
        let qrURL = await detectQRCodeURL(in: image)

        guard !recognizedLines.isEmpty || qrURL != nil else { return nil }

        let fullText = recognizedLines.joined(separator: "\n")
        let nlParser = NaturalLanguageParser()

        // Try NSDataDetector for dates and links first, then fall back to NaturalLanguageParser
        let detectedDate = detectDate(in: fullText)
        let detectedLink = qrURL ?? detectURL(in: fullText)
        let titleCandidate = chooseBestTitle(from: recognizedLines)
        let placeCandidate = chooseBestLocation(from: recognizedLines, excluding: titleCandidate)

        if let date = detectedDate {
            // Combine extracted title + date via NL parser if possible, or build directly
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd HH:mm"
            var end = date.addingTimeInterval(3600)
            var isAllDay = false
            // Check if no time component appears in recognized text
            if !containsExplicitTime(fullText) {
                isAllDay = true
                let sod = calendar.startOfDay(for: date)
                end = calendar.date(byAdding: .day, value: 1, to: sod) ?? sod.addingTimeInterval(86400)
            }
            return ParsedQuickAdd(
                kind: .event,
                title: titleCandidate,
                startDate: isAllDay ? calendar.startOfDay(for: date) : date,
                endDate: end,
                isAllDay: isAllDay,
                locationQuery: placeCandidate,
                notes: buildNotes(url: detectedLink, snippet: recognizedLines.prefix(6).joined(separator: " · ")),
                url: detectedLink
            )
        }

        // Fall back to feeding compact line to NaturalLanguageParser
        let condensed = recognizedLines.prefix(4).joined(separator: " ")
        var parsed = nlParser.parseQuickAdd(condensed, referenceDate: referenceDate, calendar: calendar)
            ?? ParsedQuickAdd(
                kind: .event,
                title: titleCandidate,
                startDate: referenceDate,
                endDate: referenceDate.addingTimeInterval(3600)
            )
        if parsed.title == "New Event" || parsed.title.count < 3 {
            parsed.title = titleCandidate
        }
        if parsed.locationQuery == nil {
            parsed.locationQuery = placeCandidate
        }
        parsed.url = detectedLink
        parsed.notes = buildNotes(url: detectedLink, snippet: recognizedLines.prefix(6).joined(separator: " · "))
        return parsed
    }

    private static func recognizeText(in image: CGImage) async -> [String] {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { req, _ in
                let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
                let lines = observations.compactMap { obs -> String? in
                    obs.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines)
                }.filter { !$0.isEmpty }
                continuation.resume(returning: lines)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: [])
            }
        }
    }

    private static func detectQRCodeURL(in image: CGImage) async -> URL? {
        await withCheckedContinuation { continuation in
            let request = VNDetectBarcodesRequest { req, _ in
                let results = (req.results as? [VNBarcodeObservation]) ?? []
                for obs in results {
                    if let payload = obs.payloadStringValue,
                       let url = URL(string: payload.trimmingCharacters(in: .whitespacesAndNewlines)),
                       url.scheme?.hasPrefix("http") == true {
                        continuation.resume(returning: url)
                        return
                    }
                }
                continuation.resume(returning: nil)
            }
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    private static func detectDate(in text: String) -> Date? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.date
    }

    private static func detectURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.url
    }

    private static func containsExplicitTime(_ text: String) -> Bool {
        text.range(of: #"\b\d{1,2}:\d{2}\b|\b\d{1,2}\s*(?:am|pm)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func chooseBestTitle(from lines: [String]) -> String {
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 4 && trimmed.count <= 70
                && !trimmed.lowercased().hasPrefix("http")
                && !trimmed.lowercased().contains("presents") {
                return trimmed
            }
        }
        return lines.first ?? "Scanned Event"
    }

    private static func chooseBestLocation(from lines: [String], excluding title: String) -> String? {
        let venueKeywords = ["hall", "theater", "theatre", "club", "center", "centre", "street", "st.", "ave", "road", "rd", "plaza", "hotel", "museum", "stadium", "room", "floor"]
        for line in lines where line != title {
            let lower = line.lowercased()
            if venueKeywords.contains(where: { lower.contains($0) }) {
                return line
            }
        }
        return nil
    }

    private static func buildNotes(url: URL?, snippet: String) -> String? {
        var parts: [String] = []
        if let url {
            parts.append("Link: \(url.absoluteString)")
        }
        if !snippet.isEmpty {
            parts.append(snippet)
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }
}
