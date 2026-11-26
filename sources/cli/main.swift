import Foundation
import TiroCore

do {
    try CLI().run(Array(CommandLine.arguments.dropFirst()))
} catch let error as CLIError {
    warn("tiro: \(error.message)")
    exit(error.exitCode)
} catch {
    warn("tiro: \(error.localizedDescription)")
    exit(1)
}

func warn(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}
