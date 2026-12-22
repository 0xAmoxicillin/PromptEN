import AppKit
import CoreGraphics
import ImageIO
import Vision

/// One line of recognised text with its Vision bounding box (normalised, origin bottom-left).
struct OCRTextBox: Equatable {
    var rect: CGRect
    var text: String
}

enum ScreenshotOCRError: LocalizedError {
    case cancelled
    case permissionDenied
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return "已取消截图"
        case .permissionDenied:
            return "截图需要「屏幕录制」权限。请在 系统设置 → 隐私与安全性 → 录屏与系统录音 中允许 PromptEN，授权后可能需要重新打开 PromptEN 再试。"
        case .captureFailed(let message):
            return message
        }
    }
}

/// 截图翻译: native region selection (`screencapture -i`), then on-device Vision OCR.
/// The temporary PNG never leaves this Mac and is deleted as soon as OCR finishes.
enum ScreenshotOCR {
    /// Hides nothing itself: the caller hides the panel first so it does not cover the content.
    @MainActor
    static func captureAndRecognize() async throws -> String {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw ScreenshotOCRError.permissionDenied
        }

        let path = NSTemporaryDirectory() + "prompten-shot-\(UUID().uuidString).png"
        defer { try? FileManager.default.removeItem(atPath: path) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", "-t", "png", path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in continuation.resume() }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: ScreenshotOCRError.captureFailed("无法启动截图工具：\(error.localizedDescription)"))
            }
        }

        // Esc / a cancelled selection leaves no file behind.
        guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: path) else {
            throw ScreenshotOCRError.cancelled
        }
        let image = try loadImage(path)
        return try await Task.detached(priority: .userInitiated) {
            try recognizeTextSync(in: image)
        }.value
    }

    /// Detects text in an existing image; also used by tests and the OCR self-check.
    static func recognizeText(inFile path: String) throws -> String {
        try recognizeTextSync(in: loadImage(path))
    }

    static func loadImage(_ path: String) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ScreenshotOCRError.captureFailed("无法读取截图")
        }
        return image
    }

    static func recognizeTextSync(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true

        // Vision's accurate model handles these scripts, including mixed Chinese + English screens.
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        let boxes: [OCRTextBox] = (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first, candidate.confidence >= 0.2 else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : OCRTextBox(rect: observation.boundingBox, text: text)
        }
        return assembleLines(boxes)
    }

    /// Turns Vision boxes into readable lines: top to bottom, and boxes that share a visual row
    /// (e.g. two columns of a screenshot) are joined left to right with a double space.
    static func assembleLines(_ boxes: [OCRTextBox]) -> String {
        let cleaned = boxes.compactMap { box -> OCRTextBox? in
            let text = box.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, box.rect.width > 0, box.rect.height > 0 else { return nil }
            return OCRTextBox(rect: box.rect, text: text)
        }
        let sorted = cleaned.sorted { a, b in
            if a.rect.midY != b.rect.midY { return a.rect.midY > b.rect.midY }
            return a.rect.minX < b.rect.minX
        }
        var rows: [[OCRTextBox]] = []
        for box in sorted {
            if let last = rows.last, sameRow(box, row: last) {
                rows[rows.count - 1].append(box)
            } else {
                rows.append([box])
            }
        }
        return rows.map { row in
            row.sorted { $0.rect.minX < $1.rect.minX }
                .map(\.text)
                .joined(separator: "  ")
        }.joined(separator: "\n")
    }

    private static func sameRow(_ box: OCRTextBox, row: [OCRTextBox]) -> Bool {
        let rowMinY = row.map { $0.rect.minY }.min() ?? box.rect.minY
        let rowMaxY = row.map { $0.rect.maxY }.max() ?? box.rect.maxY
        let overlap = min(rowMaxY, box.rect.maxY) - max(rowMinY, box.rect.minY)
        let minHeight = min(rowMaxY - rowMinY, box.rect.height)
        if minHeight > 0, overlap >= minHeight * 0.45 { return true }
        let rowMid = (rowMinY + rowMaxY) / 2
        return abs(box.rect.midY - rowMid) <= max(rowMaxY - rowMinY, box.rect.height) * 0.35
    }
}
