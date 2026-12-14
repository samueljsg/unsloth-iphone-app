import Foundation

/// A single parsed Server-Sent Event frame.
struct SSEEvent: Sendable {
    var event: String?
    var data: String
    var id: String?
}

/// Incremental SSE parser for URLSession.AsyncBytes.
/// Handles Unsloth Studio's streaming chat completions, training logs, download progress, and export streams.
enum SSEStreamParser {
    static func events(from bytes: URLSession.AsyncBytes) -> AsyncThrowingStream<SSEEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var currentEvent: String?
                var currentID: String?
                var dataLines: [String] = []

                func flushIfNeeded() {
                    guard !dataLines.isEmpty else { return }
                    let payload = dataLines.joined(separator: "\n")
                    continuation.yield(SSEEvent(event: currentEvent, data: payload, id: currentID))
                    currentEvent = nil
                    currentID = nil
                    dataLines.removeAll(keepingCapacity: true)
                }

                do {
                    for try await rawLine in bytes.lines {
                        if Task.isCancelled { break }
                        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine

                        if line.isEmpty {
                            flushIfNeeded()
                            continue
                        }

                        // SSE comments (e.g., proxy keepalive `: ping`)
                        if line.hasPrefix(":") {
                            continue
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
