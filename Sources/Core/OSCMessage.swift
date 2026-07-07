import Foundation

enum OSCValue {
    case int(Int32)
    case float(Float)
    case string(String)
    case bool(Bool)

    var intValue: Int? {
        switch self {
        case .int(let v): return Int(v)
        case .float(let v): return Int(v)
        case .bool(let v): return v ? 1 : 0
        case .string(let s): return Int(s)
        }
    }

    var floatValue: Float? {
        switch self {
        case .int(let v): return Float(v)
        case .float(let v): return v
        case .bool(let v): return v ? 1 : 0
        case .string(let s): return Float(s)
        }
    }

    var stringValue: String {
        switch self {
        case .int(let v): return String(v)
        case .float(let v): return String(v)
        case .bool(let v): return v ? "true" : "false"
        case .string(let s): return s
        }
    }

    var boolValue: Bool {
        (intValue ?? 0) != 0
    }
}

struct OSCMessage {
    var address: String
    var args: [OSCValue]

    init(_ address: String, _ args: [OSCValue] = []) {
        self.address = address
        self.args = args
    }

    func encode() -> Data {
        var data = Data()
        data.append(Self.paddedString(address))
        var typeTags = ","
        for arg in args {
            switch arg {
            case .int: typeTags += "i"
            case .float: typeTags += "f"
            case .string: typeTags += "s"
            case .bool(let b): typeTags += b ? "T" : "F"
            }
        }
        data.append(Self.paddedString(typeTags))
        for arg in args {
            switch arg {
            case .int(let v):
                var be = v.bigEndian
                data.append(Data(bytes: &be, count: 4))
            case .float(let v):
                var be = v.bitPattern.bigEndian
                data.append(Data(bytes: &be, count: 4))
            case .string(let s):
                data.append(Self.paddedString(s))
            case .bool:
                break
            }
        }
        return data
    }

    private static func paddedString(_ s: String) -> Data {
        var data = Data(s.utf8)
        data.append(0)
        while data.count % 4 != 0 { data.append(0) }
        return data
    }

    // Decodes a single message, or unwraps the messages inside a #bundle.
    static func decode(_ data: Data) -> [OSCMessage] {
        if data.starts(with: Data("#bundle".utf8)) {
            return decodeBundle(data)
        }
        if let msg = decodeMessage(data) {
            return [msg]
        }
        return []
    }

    private static func decodeBundle(_ data: Data) -> [OSCMessage] {
        var messages: [OSCMessage] = []
        var offset = 16 // "#bundle\0" + 8-byte timetag
        while offset + 4 <= data.count {
            let size = Int(readInt32(data, at: offset))
            offset += 4
            guard size > 0, offset + size <= data.count else { break }
            messages.append(contentsOf: decode(data.subdata(in: (data.startIndex + offset)..<(data.startIndex + offset + size))))
            offset += size
        }
        return messages
    }

    private static func decodeMessage(_ data: Data) -> OSCMessage? {
        var offset = 0
        guard let address = readString(data, at: &offset), address.hasPrefix("/") else { return nil }
        guard let typeTags = readString(data, at: &offset), typeTags.hasPrefix(",") else {
            return OSCMessage(address)
        }
        var args: [OSCValue] = []
        for tag in typeTags.dropFirst() {
            switch tag {
            case "i":
                guard offset + 4 <= data.count else { return nil }
                args.append(.int(readInt32(data, at: offset)))
                offset += 4
            case "f":
                guard offset + 4 <= data.count else { return nil }
                args.append(.float(Float(bitPattern: UInt32(bitPattern: readInt32(data, at: offset)))))
                offset += 4
            case "d":
                guard offset + 8 <= data.count else { return nil }
                let bits = (UInt64(UInt32(bitPattern: readInt32(data, at: offset))) << 32)
                    | UInt64(UInt32(bitPattern: readInt32(data, at: offset + 4)))
                args.append(.float(Float(Double(bitPattern: bits))))
                offset += 8
            case "s":
                guard let s = readString(data, at: &offset) else { return nil }
                args.append(.string(s))
            case "T":
                args.append(.bool(true))
            case "F":
                args.append(.bool(false))
            case "N":
                args.append(.int(0))
            case "b":
                guard offset + 4 <= data.count else { return nil }
                let size = Int(readInt32(data, at: offset))
                offset += 4 + size
                while offset % 4 != 0 { offset += 1 }
            default:
                return nil
            }
        }
        return OSCMessage(address, args)
    }

    private static func readInt32(_ data: Data, at offset: Int) -> Int32 {
        let base = data.startIndex + offset
        var value: Int32 = 0
        for i in 0..<4 {
            value = (value << 8) | Int32(data[base + i])
        }
        return value
    }

    private static func readString(_ data: Data, at offset: inout Int) -> String? {
        let base = data.startIndex + offset
        guard base < data.endIndex else { return nil }
        guard let nullIndex = data[base...].firstIndex(of: 0) else { return nil }
        let s = String(data: data[base..<nullIndex], encoding: .utf8)
        var length = nullIndex - base + 1
        while length % 4 != 0 { length += 1 }
        offset += length
        return s
    }
}
