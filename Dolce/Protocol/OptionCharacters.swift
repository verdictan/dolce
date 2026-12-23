import UIKit

/// The Mac server ignores Option for a plain character. Thus, Dolce sends the character that Option gives.
/// The tables come from the US and Spanish - ISO keyboard layouts of macOS.
@MainActor
enum OptionCharacters {
    private static let american = characters(
        #"aAsSdDfFhHgGzZxXcCvVbBqQwWErRyYtT1!2@3#4$6^5%=+9(7&-_8*0)]}oOU[{IpPlLjJ'"kK;:\|,</?NmM.>~"#,
        #"åÅßÍ∂ÎƒÏ˙Ó©˝Ω¸≈˛çÇ√◊∫ıœŒ∑„´®‰¥Á†ˇ¡⁄™€£‹¢›§ﬂ∞ﬁ≠±ª·¶‡–—•°º‚‘’øØ¨“”ˆπ∏¬Ò∆ÔæÆ˚…Ú«»≤¯÷¿˜µÂ≥˘`"#
    )
    private static let spanish = characters(
        #"aAsdDfFhgGzZxXcvVºªbqQwWeErytT1!2"3·4$65%¡¿9)7/'?8(0=+*oOpPLjJkKÑçÇ,-_NmM.:<>"#,
        #"åÅ∫∂∆ƒﬁ™ﬂΩ‹∑›©√◊\°ßœŒæÆ€€®¥†‡|ı@˝#•¢£¬∞‰‚˛”’÷⁄´¸“‘≠≈]±øØπ∏˘¶¯§ˇ˜}»„–—˙µ˚……≤≥"#
    )

    static func character(for plain: Unicode.Scalar) -> Unicode.Scalar? {
        let languages = UITextInputMode.activeInputModes.compactMap(\.primaryLanguage) + Locale.preferredLanguages
        if languages.contains(where: { $0.hasPrefix("es") }) { return spanish[plain] }
        return languages.first?.hasPrefix("en") == true ? american[plain] : nil
    }

    private static func characters(_ plain: String, _ withOption: String) -> [Unicode.Scalar: Unicode.Scalar] {
        Dictionary(uniqueKeysWithValues: zip(plain.unicodeScalars, withOption.unicodeScalars))
    }
}
