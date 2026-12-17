import UIKit

/// Passage entre la photo de profil locale (réglages de l'app) et le petit avatar envoyé au serveur.
/// Format serveur : un JPEG 256 px en base64, ou « emoji:<emoji>|<couleur hex> ».
enum AvatarCodec {
    static let imageKey = "profile.imageBase64"
    static let emojiKey = "profile.customEmoji"
    static let colorKey = "profile.customEmojiBgHex"
    private static let maxEncodedLength = 55_000

    /// Avatar tel qu'il doit être publié, d'après les réglages locaux. Chaîne vide : aucune photo.
    static func localAvatar(_ defaults: UserDefaults = .standard) -> String {
        let emoji = defaults.string(forKey: emojiKey) ?? ""
        if !emoji.isEmpty { return "emoji:\(emoji)|\(defaults.string(forKey: colorKey) ?? "#C084FC")" }
        let photo = defaults.string(forKey: imageKey) ?? ""
        guard !photo.isEmpty else { return "" }
        // Le calcul est mémorisé : les réglages de l'app changent souvent, la photo rarement.
        if let cached, cached.source == photo.hashValue { return cached.result }
        let result = compressed(photoBase64: photo) ?? ""
        cached = (photo.hashValue, result)
        return result
    }

    private nonisolated(unsafe) static var cached: (source: Int, result: String)?

    /// Applique un avatar reçu du serveur aux réglages locaux.
    static func apply(_ avatar: String, to defaults: UserDefaults = .standard) {
        if let parsed = parse(avatar), let emoji = parsed.emoji {
            defaults.set(emoji, forKey: emojiKey)
            defaults.set(parsed.colorHex ?? "#C084FC", forKey: colorKey)
            defaults.set("", forKey: imageKey)
        } else if avatar.isEmpty {
            defaults.set("", forKey: emojiKey)
            defaults.set("", forKey: imageKey)
        } else {
            defaults.set(avatar, forKey: imageKey)
            defaults.set("", forKey: emojiKey)
        }
    }

    /// Décompose un avatar serveur : soit un emoji et sa couleur, soit une photo.
    static func parse(_ avatar: String) -> (emoji: String?, colorHex: String?, photo: String?)? {
        guard !avatar.isEmpty else { return nil }
        if avatar.hasPrefix("emoji:") {
            let body = avatar.dropFirst("emoji:".count)
            let parts = body.split(separator: "|", maxSplits: 1).map(String.init)
            // Données venant du serveur : un seul emoji, une couleur hexadécimale valide, rien d'autre.
            let emoji = parts.first.map { String($0.prefix(1)) }
            let hex = parts.count > 1 ? parts[1] : nil
            let validHex = hex.flatMap { h -> String? in
                let digits = h.hasPrefix("#") ? String(h.dropFirst()) : h
                return (digits.count == 6 || digits.count == 8) && digits.allSatisfy(\.isHexDigit) ? h : nil
            }
            return (emoji, validHex, nil)
        }
        return (nil, nil, avatar)
    }

    /// Recadre au carré, réduit à 256 px et compresse sous la limite du serveur.
    static func compressed(photoBase64: String) -> String? {
        guard let source = SafeImage.decode(base64: photoBase64, maxPixel: 1024) else { return nil }
        let side = min(source.size.width, source.size.height)
        guard side > 0 else { return nil }
        let target = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scale = target.width / side
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            source.draw(in: CGRect(x: -(source.size.width - side) / 2 * scale, y: -(source.size.height - side) / 2 * scale,
                                   width: source.size.width * scale, height: source.size.height * scale))
        }
        for quality in stride(from: 0.8, through: 0.3, by: -0.1) {
            if let jpeg = resized.jpegData(compressionQuality: quality) {
                let encoded = jpeg.base64EncodedString()
                if encoded.count < maxEncodedLength { return encoded }
            }
        }
        return nil
    }
}
