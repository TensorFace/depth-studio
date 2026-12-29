import CoreGraphics
import Foundation

@main
struct Checks {
    static func main() throws {
        try checkLanguages()
        checkViewport()
    }

    static func strings(_ language: String) throws -> [String: String] {
        let file = URL(fileURLWithPath: "Resources/\(language).lproj/Localizable.strings")
        let data = try Data(contentsOf: file)
        let strings = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
        let count = String(decoding: data, as: UTF8.self).split(separator: "\n").count
        precondition(strings.count == count, "Duplicate translation key")
        return strings
    }

    static func checkLanguages() throws {
        let english = try strings("en")
        let chinese = try strings("zh-Hans")
        precondition(Set(english.keys) == Set(chinese.keys))
        for (key, value) in english {
            let tokens = /%(?:\.\d+)?[@df%]/
            let translated = chinese[key]!
            precondition(!translated.isEmpty && !value.isEmpty)
            precondition(
                value.matches(of: tokens).map(\.output) == translated.matches(of: tokens).map(\.output), key)
        }
        let sources = try FileManager.default.contentsOfDirectory(atPath: "Sources")
        for path in sources where path.hasSuffix(".swift") {
            let source = try String(contentsOfFile: "Sources/" + path, encoding: .utf8)
            for match in source.matches(of: /tr\(\s*"([^"]+)"/) {
                let key = match.1.replacingOccurrences(of: "\\n", with: "\n")
                precondition(english[key] != nil, "Missing translation in \(path) for \(key)")
            }
        }
        print("PASS · \(english.count) localized strings and format arguments")
    }

    static func checkViewport() {
        var checks = 0
        for split in [0.15, 0.5, 0.85, 1.0] {
            for fill in [false, true] {
                for zoom in [1.0, 1.5, 3.0] {
                    let view = Viewport(
                        canvas: CGSize(width: 960, height: 470), ratio: 16.0 / 9.0,
                        split: split, fill: fill, zoom: zoom, offset: CGPoint(x: 0.2, y: -0.3))
                    for right in view.paired ? [false, true] : [false] {
                        let pane = view.pane(right)
                        let point = CGPoint(x: pane.midX, y: pane.midY)
                        let source = view.source(point)!
                        let projected = view.screen(source, right: right)!
                        precondition(abs(projected.x - point.x) < 1e-6 && abs(projected.y - point.y) < 1e-6)
                        checks += 1
                    }
                }
            }
        }
        print("PASS · \(checks) viewport round trips")
    }
}
