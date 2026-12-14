import Foundation

/// Turns RomM's region and language names into flag emoji, like RomM's card flags.
enum Flags {
    private static let regions: [String: String] = [
        "usa": "🇺🇸", "us": "🇺🇸", "north america": "🇺🇸", "europe": "🇪🇺", "eu": "🇪🇺", "japan": "🇯🇵", "jp": "🇯🇵",
        "world": "🌐", "korea": "🇰🇷", "china": "🇨🇳", "taiwan": "🇹🇼", "australia": "🇦🇺", "brazil": "🇧🇷",
        "canada": "🇨🇦", "germany": "🇩🇪", "france": "🇫🇷", "spain": "🇪🇸", "italy": "🇮🇹", "uk": "🇬🇧",
        "united kingdom": "🇬🇧", "netherlands": "🇳🇱", "sweden": "🇸🇪", "russia": "🇷🇺", "asia": "🌏",
    ]
    private static let languages: [String: String] = [
        "english": "🇬🇧", "en": "🇬🇧", "french": "🇫🇷", "fr": "🇫🇷", "spanish": "🇪🇸", "es": "🇪🇸",
        "german": "🇩🇪", "de": "🇩🇪", "italian": "🇮🇹", "it": "🇮🇹", "japanese": "🇯🇵", "ja": "🇯🇵",
        "dutch": "🇳🇱", "nl": "🇳🇱", "portuguese": "🇵🇹", "pt": "🇵🇹", "chinese": "🇨🇳", "zh": "🇨🇳",
        "korean": "🇰🇷", "ko": "🇰🇷", "swedish": "🇸🇪", "sv": "🇸🇪", "russian": "🇷🇺", "ru": "🇷🇺",
    ]

    static func region(_ name: String) -> String? { regions[name.lowercased()] }
    static func language(_ name: String) -> String? { languages[name.lowercased()] }
}
