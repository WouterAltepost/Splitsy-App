import Foundation

/// A photo of a bar (`bar-photos`), inside or out: from Google Places, or since phase 10 one of Splitsy's own. Only its name comes back at first; the image
/// is fetched when it's shown. Google's terms don't allow storing either, so nothing here is written to disk.
nonisolated struct BarPhoto: Codable, Hashable, Identifiable, Sendable {
    /// "places/<id>/photos/<id>": what the function needs to fetch the image.
    let name: String
    let width: Int
    let height: Int
    /// The contributor Google requires us to credit.
    let author: String?
    let authorURI: URL?

    var id: String { name }

    /// One of Splitsy's own photos, added in the founders portal (phase 10), rather than one from Google Maps.
    var isSplitsyPhoto: Bool { name.hasPrefix("splitsy/") }

    enum CodingKeys: String, CodingKey {
        case name
        case width
        case height
        case author
        case authorURI = "author_uri"
    }

    init(name: String, width: Int, height: Int, author: String?, authorURI: URL?) {
        self.name = name
        self.width = width
        self.height = height
        self.author = author
        self.authorURI = authorURI
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        width = try container.decodeIfPresent(Int.self, forKey: .width) ?? 0
        height = try container.decodeIfPresent(Int.self, forKey: .height) ?? 0
        author = try container.decodeIfPresent(String.self, forKey: .author)
        // A malformed link only loses the credit's link, never the photo.
        authorURI = (try? container.decodeIfPresent(String.self, forKey: .authorURI)).flatMap { $0 }.flatMap(URL.init(string:))
    }

    static let samples: [BarPhoto] = [
        BarPhoto(name: "places/sample/photos/inside", width: 1200, height: 800, author: "Sam de Vries", authorURI: nil),
        BarPhoto(name: "places/sample/photos/bar", width: 1200, height: 800, author: "A visitor", authorURI: nil),
        BarPhoto(name: "places/sample/photos/front", width: 1200, height: 800, author: nil, authorURI: nil),
    ]
}
