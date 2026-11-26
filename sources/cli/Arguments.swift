import Foundation

struct CLIError: Error {
    let message: String
    let exitCode: Int32

    init(_ message: String, exitCode: Int32 = 1) {
        self.message = message
        self.exitCode = exitCode
    }

    static func usage(_ message: String) -> CLIError { CLIError(message, exitCode: 64) }
}

/// Flags and options are taken out as they're asked for; what's left is positional.
struct Arguments {
    private var args: [String]
    /// Everything after `--` is taken as it is.
    private var literal: [String] = []

    init(_ args: [String]) {
        if let dashes = args.firstIndex(of: "--") {
            self.args = Array(args[..<dashes])
            literal = Array(args[(dashes + 1)...])
        } else {
            self.args = args
        }
    }

    mutating func flag(_ names: String...) -> Bool {
        let before = args.count
        args.removeAll(where: names.contains)
        return args.count != before
    }

    /// `--name value` or `--name=value`.
    mutating func option(_ name: String) throws -> String? { try options(name).last }

    mutating func options(_ name: String) throws -> [String] {
        var values: [String] = []
        while let i = args.firstIndex(where: { $0 == name || $0.hasPrefix(name + "=") }) {
            if args[i] == name {
                guard i + 1 < args.count else { throw CLIError.usage("\(name) needs a value") }
                values.append(args[i + 1])
                args.removeSubrange(i...(i + 1))
            } else {
                values.append(String(args[i].dropFirst(name.count + 1)))
                args.remove(at: i)
            }
        }
        return values
    }

    mutating func number(_ name: String) throws -> Int? {
        guard let raw = try option(name) else { return nil }
        guard let n = Int(raw), n >= 0 else { throw CLIError.usage("\(name) needs a number, not '\(raw)'") }
        return n
    }

    /// What's left, once every flag has been asked for. `-word` is a word (search excludes it).
    mutating func rest() throws -> [String] {
        if let unknown = args.first(where: { $0.hasPrefix("--") }) { throw CLIError.usage("unknown option '\(unknown)'") }
        defer { args = []; literal = [] }
        return args + literal
    }

    mutating func none() throws {
        if let extra = try rest().first { throw CLIError.usage("unexpected '\(extra)'") }
    }

    /// Exactly one positional argument, or `fallback`.
    mutating func one(_ what: String, or fallback: String? = nil) throws -> String {
        let rest = try rest()
        guard rest.count <= 1 else { throw CLIError.usage("unexpected '\(rest[1])'") }
        guard let value = rest.first ?? fallback else { throw CLIError.usage("which note? pass \(what)") }
        return value
    }
}
