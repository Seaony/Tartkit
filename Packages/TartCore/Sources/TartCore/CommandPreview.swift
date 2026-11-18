import Foundation

public enum CommandPreview {
    public static func quote(_ word: String) -> String {
        let literal = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./:@%+,-=")
        if !word.isEmpty && word.unicodeScalars.allSatisfy(literal.contains) { return word }
        return "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func render(_ arguments: [String], executable: String = "tart") -> String {
        ([executable] + TartLog.redactedArguments(arguments)).map(quote).joined(separator: " ")
    }
}
