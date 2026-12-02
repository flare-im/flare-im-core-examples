import FlareCoreAppleSDK
import Foundation

enum ComposerMediaUploadPayload {
    static func imagePayload(localPayload: [String: Any], uploaded: MediaUploadResponse) -> [String: Any] {
        let mediaId = uploaded.fileId
        var payload: [String: Any] = [
            "imageId": mediaId,
            "mimeType": uploaded.mimeType
        ]
        if let description = string(localPayload, "description") {
            payload["description"] = description
        }
        if let sourceUrl = [uploaded.url, uploaded.cdnUrl].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            payload["sourceUrl"] = sourceUrl
        }
        payload["size"] = uploaded.size
        if let width = int(localPayload, "width") {
            payload["width"] = width
        }
        if let height = int(localPayload, "height") {
            payload["height"] = height
        }
        return payload
    }

    static func audioPayload(localPayload: [String: Any], uploaded: MediaUploadResponse) -> [String: Any] {
        let mediaId = uploaded.fileId
        var payload: [String: Any] = [
            "audioId": mediaId,
            "description": string(localPayload, "description") ?? String(localized: "Voice message"),
            "mimeType": uploaded.mimeType
        ]
        if let sourceUrl = [uploaded.url, uploaded.cdnUrl].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            payload["sourceUrl"] = sourceUrl
        }
        payload["size"] = uploaded.size
        if let durationMs = int(localPayload, "durationMs") {
            payload["durationMs"] = durationMs
        }
        return payload
    }

    private static func string(_ map: [String: Any], _ keys: String...) -> String? {
        for key in keys {
            if let value = map[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
        }
        return nil
    }

    private static func int(_ map: [String: Any], _ keys: String...) -> Int? {
        for key in keys {
            if let value = map[key] as? Int { return value }
            if let value = map[key] as? Int32 { return Int(value) }
            if let value = map[key] as? Int64 { return Int(value) }
            if let value = map[key] as? UInt64 { return Int(value) }
            if let value = map[key] as? Double { return Int(value) }
            if let value = map[key] as? String, let parsed = Int(value) { return parsed }
        }
        return nil
    }

}
