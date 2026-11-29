// ImageUploadService.swift
// Uploads photos (profile pictures, Lammah covers, receipts) to Cloudinary and
// returns a web link to the image. That link is what we save in Firestore.
//
// 📘 Learning note: why Cloudinary and not Firebase Storage?
// Firebase Storage now needs the paid Blaze plan. Cloudinary's free plan needs no
// card and is enough for a class project (about 25 GB a month).
//
// Setup (once, see docs/GETTING_STARTED.md, Part 7):
//   1. Free account at cloudinary.com → note your "cloud name".
//   2. Settings → Upload → Add upload preset → Signing mode: **Unsigned**.
//   3. Copy docs/Cloudinary.example.plist to Benah/Cloudinary.plist and fill both values.
//      Cloudinary.plist is in .gitignore, so it is not uploaded to GitHub.
//
// Usage from a view model:
//   let url = try await session.imageUploader.upload(image, folder: "profiles")

import UIKit

protocol ImageUploadService: AnyObject, Sendable {
    /// Uploads a photo and returns its https link.
    func upload(_ image: UIImage, folder: String) async throws -> URL
}

enum ImageUploadError: LocalizedError {
    case notConfigured
    case couldNotEncodeImage
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Image upload isn't set up yet (Cloudinary.plist is missing)."
        case .couldNotEncodeImage: "This photo couldn't be read. Try another one."
        case .server(let message): "Upload failed: \(message)"
        }
    }
}

/// The two values from Cloudinary.plist.
struct CloudinaryConfig {
    let cloudName: String
    let uploadPreset: String

    /// Reads Cloudinary.plist from the app, or nil if it isn't there / not filled in.
    static func load(bundle: Bundle = .main) -> CloudinaryConfig? {
        guard let url = bundle.url(forResource: "Cloudinary", withExtension: "plist"),
              let dict = NSDictionary(contentsOf: url) as? [String: String],
              let cloudName = dict["CloudName"], !cloudName.isEmpty, !cloudName.hasPrefix("YOUR_"),
              let preset = dict["UploadPreset"], !preset.isEmpty, !preset.hasPrefix("YOUR_")
        else { return nil }
        return CloudinaryConfig(cloudName: cloudName, uploadPreset: preset)
    }
}

final class CloudinaryUploadService: ImageUploadService, @unchecked Sendable {
    private let config: CloudinaryConfig?
    private let session: URLSession

    init(config: CloudinaryConfig? = .load(), session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    func upload(_ image: UIImage, folder: String) async throws -> URL {
        guard let config else { throw ImageUploadError.notConfigured }
        guard let jpeg = image.resizedForUpload().jpegData(compressionQuality: 0.75) else {
            throw ImageUploadError.couldNotEncodeImage
        }

        // A "multipart/form-data" request: like a web form with fields and a file.
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: URL(string: "https://api.cloudinary.com/v1_1/\(config.cloudName)/image/upload")!)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        field("upload_preset", config.uploadPreset)
        field("folder", "benah/\(folder)")
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"photo.jpg\"\r\n")
        body.append("Content-Type: image/jpeg\r\n\r\n")
        body.append(jpeg)
        body.append("\r\n--\(boundary)--\r\n")

        let (data, response) = try await session.upload(for: request, from: body)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let message = (json?["error"] as? [String: Any])?["message"] as? String ?? "HTTP error"
            throw ImageUploadError.server(message)
        }
        guard let link = json?["secure_url"] as? String, let url = URL(string: link) else {
            throw ImageUploadError.server("No link in the answer")
        }
        return url
    }
}

/// Without Cloudinary: saves the photo on the phone and returns a local file link.
final class LocalImageUploadService: ImageUploadService, @unchecked Sendable {
    func upload(_ image: UIImage, folder: String) async throws -> URL {
        guard let jpeg = image.resizedForUpload().jpegData(compressionQuality: 0.75) else {
            throw ImageUploadError.couldNotEncodeImage
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(folder)-\(UUID().uuidString).jpg")
        try jpeg.write(to: url)
        return url
    }
}

private extension Data {
    mutating func append(_ string: String) {
        append(Data(string.utf8))
    }
}

extension UIImage {
    /// Shrinks big camera photos (12 MP) so uploads are fast and stay inside the free plan.
    func resizedForUpload(maxSide: CGFloat = 1600) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
