import Foundation
import ImageIO
import Vision
import FrameCore

/// Native macOS offline OCR for burned-in subtitle detection using Apple Vision.
enum HardSubtitleOCRService {
    private static let maxPayloadBytes = 180 * 1024

    static func recognize(base64JPEG: String, language: String = "auto") async -> String {
        guard !base64JPEG.isEmpty,
              base64JPEG.utf8.count <= (maxPayloadBytes * 4) / 3 + 16,
              let data = Data(base64Encoded: base64JPEG),
              !data.isEmpty, data.count <= maxPayloadBytes else { return "" }

        return await Task.detached(priority: .utility) {
            guard !Task.isCancelled,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return "" }
            return recognizeSync(cgImage: image, language: language)
        }.value
    }

    static func recognize(cgImage: CGImage, language: String = "auto") async -> String {
        await Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return "" }
            return recognizeSync(cgImage: cgImage, language: language)
        }.value
    }

    private static func recognizeSync(cgImage: CGImage, language: String) -> String {
        let request = VNRecognizeTextRequest()
        // .accurate is required by Apple Vision for CJK (zh-Hans, zh-Hant, ja-JP, ko-KR);
        // .fast only supports 6 Latin languages and fails on Chinese subtitles.
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        switch language {
        case "zh":
            request.automaticallyDetectsLanguage = false
            request.recognitionLanguages = ["zh-Hans", "zh-Hant"]
        case "en":
            request.automaticallyDetectsLanguage = false
            request.recognitionLanguages = ["en-US"]
        case "ja":
            request.automaticallyDetectsLanguage = false
            request.recognitionLanguages = ["ja-JP"]
        case "ko":
            request.automaticallyDetectsLanguage = false
            request.recognitionLanguages = ["ko-KR"]
        case "all":
            request.automaticallyDetectsLanguage = true
        default:
            request.automaticallyDetectsLanguage = true
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]
        }
        request.minimumTextHeight = 0.04

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return lines.joined(separator: " ")
        } catch {
            return ""
        }
    }
}

/// Privacy-preserving SponsorBlock client (queries only 4-char SHA-256 prefix of video ID).
enum SponsorBlockClient {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 6
        return URLSession(configuration: config)
    }()

    static func fetchSegments(for videoID: String) async -> [SponsorSegment] {
        guard let url = SponsorBlockCodec.lookupURL(for: videoID) else { return [] }
        var request = URLRequest(url: url)
        request.setValue("DouTube-macOS/0.5", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return [] }
            return SponsorBlockCodec.parseResponse(data, videoID: videoID)
        } catch {
            return []
        }
    }
}
