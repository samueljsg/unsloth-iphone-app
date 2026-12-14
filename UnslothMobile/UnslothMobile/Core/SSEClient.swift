import Foundation

/// A single parsed Server-Sent Event frame.
struct SSEEvent: Sendable {
    var event: String?
    var data: String
    var id: String?
}

/// Incremental SSE parser for URLSession.AsyncBytes.
/// Reads raw UTF-8 lines (preserving empty lines, unlike `AsyncBytes.lines` which drops them)
/// so Server-Sent Event frames flush immediately on every `\n\n` boundary.
enum SSEStreamParser {
    static func events(from bytes: URLSession.AsyncBytes) -> AsyncThrowingStream<SSEEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var currentEvent: String?
                var currentID: String?
                var dataLines: [String] = []
                var lineBuffer = Data()
                lineBuffer.reserveCapacity(512)

                func flushIfNeeded() {
                    guard !dataLines.isEmpty else { return }
                    let payload = dataLines.joined(separator: "\n")
                    continuation.yield(SSEEvent(event: currentEvent, data: payload, id: currentID))
                    currentEvent = nil
                    currentID = nil
                    dataLines.removeAll(keepingCapacity: true)
                }

                func processLine(_ rawLine: String) {
                    let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine

                    if line.isEmpty {
                        flushIfNeeded()
                        return
                    }

                    // SSE comments (e.g., proxy keepalive `: ping`)
                    if line.hasPrefix(":") {
                        return
                    }

                    if let colonIdx = line.firstIndex(of: ":") {
                        let field = String(line[..<colonIdx])
                        var value = String(line[line.index(after: colonIdx)...])
                        if value.hasPrefix(" ") {
                            value.removeFirst()
                        }
                        switch field {
                        case "data":
                            dataLines.append(value)
                        case "event":
                            currentEvent = value
                        case "id":
                            currentID = value
                        default:
                            break
                        }
                    } else if line == "data" {
                        dataLines.append("")
                    }
                }

                do {
                    for try await byte in bytes {
                        if Task.isCancelled { break }
                        if byte == 0x0A { // '\n'
                            let line = String(data: lineBuffer, encoding: .utf8) ?? ""
                            lineBuffer.removeAll(keepingCapacity: true)
                            processLine(line)
                        } else {
                            lineBuffer.append(byte)
                        }
                    }
                    if !lineBuffer.isEmpty {
                        let trailing = String(data: lineBuffer, encoding: .utf8) ?? ""
                        processLine(trailing)
                    }
                    flushIfNeeded()
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
