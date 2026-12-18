import SwiftUI
import ImageIO

/// Décodage prudent des photos : les avatars d'amis viennent d'un serveur, donc on refuse
/// les fichiers démesurés ou aux dimensions déclarées absurdes (bombe de décompression).
enum SafeImage {
    private static let cache = NSCache<NSString, UIImage>()
    private static let maxBytes = 400_000
    private static let maxSide = 8_192

    static func decode(base64: String, maxPixel: Int = 512) -> UIImage? {
        guard !base64.isEmpty, base64.utf8.count <= maxBytes * 4 / 3 + 8 else { return nil }
        let key = "\(base64.hashValue)-\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let data = Data(base64Encoded: base64), data.count <= maxBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= maxSide, h <= maxSide else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: key)
        return image
    }
}

struct AvatarView: View {
    @AppStorage("settings.privacyMode") private var privacyMode = false

    let initials: String
    let gender: Gender?
    var encounterType: EncounterType? = nil
    var photoDataBase64: String = ""
    var customEmoji: String = ""
    var customEmojiBackgroundHex: String = "#C084FC"
    var size: CGFloat = 40
    var respectsPrivacyMode: Bool = true

    private var uiImage: UIImage? {
        SafeImage.decode(base64: photoDataBase64)
    }

    private var shouldMaskIdentity: Bool {
        privacyMode && respectsPrivacyMode
    }

    var body: some View {
        ZStack {
            if shouldMaskIdentity {
                Circle().fill(Color.themeSurface)
                Image(systemName: "lock.fill")
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundColor(.themeAccent)
            } else if let uiImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else if !customEmoji.isEmpty {
                Circle().fill(Color(hex: customEmojiBackgroundHex))
                Text(customEmoji)
                    .font(.system(size: size * 0.42))
            } else {
                Circle().fill(Color.avatarBG(for: gender))
                Text(initials)
                    .font(.system(size: size * 0.35, weight: .bold, design: .rounded))
                    .foregroundColor(Color.avatarFG(for: gender))
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if let encounterType, !shouldMaskIdentity {
                Text(encounterType.emoji)
                    .font(.system(size: max(10, size * 0.28)))
                    .padding(3)
                    .background(Circle().fill(Color.themeBlack))
                    .overlay(Circle().stroke(Color.themeSilver.opacity(0.35), lineWidth: 1))
                    .offset(x: 2, y: 2)
            }
        }
    }
}
