import Foundation

struct ImageElement: Equatable {
    public let type: Int
    let imagePath: String
    let videoPath: String?
    let messageID: String
    let imageSources: [String]
    let thumbnailSources: [String]

    init(type: Int, imagePath: String, videoPath: String? = nil, messageID: String = "",
         imageSources: [String] = [], thumbnailSources: [String] = []) {
        self.type = type
        self.imagePath = imagePath
        self.videoPath = videoPath
        self.messageID = messageID
        self.imageSources = imageSources.isEmpty ? (imagePath.isEmpty ? [] : [imagePath]) : imageSources
        self.thumbnailSources = thumbnailSources
    }
}
