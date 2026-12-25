import Foundation

/// SSE framing must preserve empty lines; URLSession.AsyncBytes.lines skips them.
struct CoachEventStreamParser {
    struct Event {
        let name: String
        let data: String
    }

    private var line: [UInt8] = []
    private var previousWasCR = false
    private var isFirstLine = true
    private var eventName = "message"
    private var dataLines: [String] = []

    mutating func append(_ byte: UInt8) -> Event? {
        if byte == 10 && previousWasCR {
            previousWasCR = false
            return nil
        }
        previousWasCR = byte == 13
        if byte == 10 || byte == 13 {
            return consumeLine()
        }
        line.append(byte)
        return nil
    }

    mutating func finish() -> Event? {
        if !line.isEmpty, let event = consumeLine() { return event }
        return dispatch()
    }

    private mutating func consumeLine() -> Event? {
        var value = String(decoding: line, as: UTF8.self)
        line.removeAll(keepingCapacity: true)
        if isFirstLine {
            isFirstLine = false
            if value.first == "\u{FEFF}" { value.removeFirst() }
        }
        if value.isEmpty { return dispatch() }
        if value.hasPrefix(":") { return nil }
        let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let field = parts[0]
        var content = parts.count == 2 ? String(parts[1]) : ""
        if content.first == " " { content.removeFirst() }
        switch field {
        case "event": eventName = content.isEmpty ? "message" : content
        case "data": dataLines.append(content)
        default: break
        }
        return nil
    }

    private mutating func dispatch() -> Event? {
        defer {
            eventName = "message"
            dataLines.removeAll(keepingCapacity: true)
        }
        guard !dataLines.isEmpty else { return nil }
        return Event(name: eventName, data: dataLines.joined(separator: "\n"))
    }
}
