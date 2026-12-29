import Foundation

enum Language: String, CaseIterable {
    case system, en
    case chinese = "zh-Hans"

    var title: String {
        switch self {
        case .system: tr("System default")
        case .en: "English"
        case .chinese: "简体中文"
        }
    }

    static let preference = "interfaceLanguage"
    static let english = translations("en")
    static let chineseStrings = translations("zh-Hans")

    private static func translations(_ code: String) -> Bundle {
        guard let path = Bundle.main.path(forResource: code, ofType: "lproj"),
            let bundle = Bundle(path: path)
        else { return .main }
        return bundle
    }

    static var bundle: Bundle {
        let saved = UserDefaults.standard.string(forKey: preference)
        switch Language(rawValue: saved ?? "") ?? .system {
        case .system: return Bundle.main
        case .en: return english
        case .chinese: return chineseStrings
        }
    }
}

func tr(_ key: String, _ arguments: CVarArg...) -> String {
    let text = Language.bundle.localizedString(forKey: key, value: nil, table: nil)
    return arguments.isEmpty ? text : String(format: text, arguments: arguments)
}
