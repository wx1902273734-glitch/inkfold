import Foundation
import UniformTypeIdentifiers

enum LocalImages {
    static func read(path: String, directory: URL) -> (Data, String)? {
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        let file = root.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
        guard file.path.hasPrefix(root.path + "/"),
              let type = UTType(filenameExtension: file.pathExtension), type.conforms(to: .image),
              let mime = type.preferredMIMEType,
              let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        return (data, mime)
    }

    // Only rewrite img attributes emitted by our renderer.
    static func embed(in html: String, directory: URL?) -> String {
        guard let directory else { return html }
        let result = NSMutableString(string: html)
        let images = try! NSRegularExpression(pattern: #"<img src="([^"]+)" alt="[^"]*">"#)
        for match in images.matches(in: html, range: NSRange(location: 0, length: result.length)).reversed() {
            let range = match.range(at: 1)
            let source = result.substring(with: range).replacingOccurrences(of: "&amp;", with: "&")
            guard let url = URLComponents(string: source), url.scheme == nil, url.host == nil,
                  !url.path.hasPrefix("/"), let (data, mime) = read(path: url.path, directory: directory) else { continue }
            result.replaceCharacters(in: range, with: "data:\(mime);base64,\(data.base64EncodedString())")
        }
        return result as String
    }
}
