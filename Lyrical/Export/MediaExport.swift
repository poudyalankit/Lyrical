import AVFoundation

extension AVAssetExportSession {
    /// Keep the iOS 17 path until the deployment target supports async throwing exports.
    func writeMedia(to url: URL, as type: AVFileType) async throws {
        if #available(iOS 18, macOS 15, *) {
            try await export(to: url, as: type)
        } else {
            outputURL = url
            outputFileType = type
            await export()
            if let error { throw error }
            guard status == .completed else { throw ExportError.couldNotCreateExporter }
        }
    }
}
