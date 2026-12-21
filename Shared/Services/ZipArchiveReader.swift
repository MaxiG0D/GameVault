import Compression
import Foundation

enum ZipArchiveError: LocalizedError, Sendable {
    case invalidArchive
    case unsupportedCompression(UInt16)
    case decompressionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            "The selected file is not a valid ZIP archive."
        case .unsupportedCompression(let method):
            "Unsupported ZIP compression method (\(method))."
        case .decompressionFailed(let fileName):
            "Failed to decompress \(fileName)."
        }
    }
}

enum ZipArchiveReader {
    private static let eocdSignature: UInt32 = 0x0605_4b50
    private static let centralHeaderSignature: UInt32 = 0x0201_4b50
    private static let localHeaderSignature: UInt32 = 0x0403_4b50
    private static let maxUncompressedBytes = 128 * 1024 * 1024

    static func extractFiles(from data: Data, matchingBasenames: Set<String>? = nil) throws -> [String: Data] {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else {
            throw ZipArchiveError.invalidArchive
        }

        let targetLowercased = matchingBasenames.map { Set($0.map { $0.lowercased() }) }

        guard let eocdOffset = findEOCDOffset(in: bytes) else {
            throw ZipArchiveError.invalidArchive
        }

        let entryCount = Int(readUInt16LE(bytes, at: eocdOffset + 10))
        let centralDirOffset = Int(readUInt32LE(bytes, at: eocdOffset + 16))
        guard centralDirOffset >= 0 && centralDirOffset <= bytes.count else {
            throw ZipArchiveError.invalidArchive
        }

        var cursor = centralDirOffset
        var result: [String: Data] = [:]

        for _ in 0..<entryCount {
            guard cursor + 46 <= bytes.count,
                  readUInt32LE(bytes, at: cursor) == centralHeaderSignature else {
                throw ZipArchiveError.invalidArchive
            }

            let method = readUInt16LE(bytes, at: cursor + 10)
            let compressedSize = Int(readUInt32LE(bytes, at: cursor + 20))
            let uncompressedSize = Int(readUInt32LE(bytes, at: cursor + 24))
            let fileNameLength = Int(readUInt16LE(bytes, at: cursor + 28))
            let extraLength = Int(readUInt16LE(bytes, at: cursor + 30))
            let commentLength = Int(readUInt16LE(bytes, at: cursor + 32))
            let localHeaderOffset = Int(readUInt32LE(bytes, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + fileNameLength
            guard nameEnd <= bytes.count else {
                throw ZipArchiveError.invalidArchive
            }

            let fullName = String(decoding: bytes[nameStart..<nameEnd], as: UTF8.self)
            cursor = nameEnd + extraLength + commentLength

            if fullName.hasSuffix("/") || fullName.hasPrefix("__MACOSX/") || fullName.contains("/__MACOSX/") {
                continue
            }

            let basename = (fullName as NSString).lastPathComponent
            guard !basename.isEmpty else { continue }

            if let targetLowercased, !targetLowercased.contains(basename.lowercased()) {
                continue
            }

            guard localHeaderOffset >= 0,
                  localHeaderOffset + 30 <= bytes.count,
                  readUInt32LE(bytes, at: localHeaderOffset) == localHeaderSignature else {
                throw ZipArchiveError.invalidArchive
            }

            let localNameLen = Int(readUInt16LE(bytes, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16LE(bytes, at: localHeaderOffset + 28))
            let payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let payloadEnd = payloadStart + compressedSize

            guard payloadStart >= 0, payloadEnd <= bytes.count else {
                throw ZipArchiveError.invalidArchive
            }

            let payload = Data(bytes[payloadStart..<payloadEnd])
            switch method {
            case 0:
                result[basename] = payload
            case 8:
                result[basename] = try inflateDeflate(
                    payload,
                    expectedSize: uncompressedSize,
                    fileName: basename
                )
            default:
                throw ZipArchiveError.unsupportedCompression(method)
            }
        }

        return result
    }

    static func extractUTF8TextFiles(from data: Data, matchingBasenames: Set<String>) throws -> [String: String] {
        let rawFiles = try extractFiles(from: data, matchingBasenames: matchingBasenames)
        var textFiles: [String: String] = [:]
        for (name, fileData) in rawFiles {
            textFiles[name] = String(decoding: fileData, as: UTF8.self)
        }
        return textFiles
    }

    private static func findEOCDOffset(in bytes: [UInt8]) -> Int? {
        let maxCommentLength = 65_535
        let minOffset = max(0, bytes.count - 22 - maxCommentLength)
        var offset = bytes.count - 22
        while offset >= minOffset {
            if readUInt32LE(bytes, at: offset) == eocdSignature {
                return offset
            }
            offset -= 1
        }
        return nil
    }

    private static func inflateDeflate(_ compressed: Data, expectedSize: Int, fileName: String) throws -> Data {
        if compressed.isEmpty {
            return Data()
        }

        var capacity = min(max(expectedSize, compressed.count * 4, 1024), maxUncompressedBytes)
        while capacity <= maxUncompressedBytes {
            var destination = [UInt8](repeating: 0, count: capacity)
            let decodedCount: Int = compressed.withUnsafeBytes { rawBuffer in
                guard let sourcePtr = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return destination.withUnsafeMutableBufferPointer { destBuffer in
                    guard let destPtr = destBuffer.baseAddress else { return 0 }
                    return compression_decode_buffer(
                        destPtr,
                        capacity,
                        sourcePtr,
                        rawBuffer.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }

            if decodedCount == 0 {
                throw ZipArchiveError.decompressionFailed(fileName)
            }

            if decodedCount < capacity || (expectedSize > 0 && decodedCount == expectedSize) {
                return Data(destination[0..<decodedCount])
            }

            if capacity == maxUncompressedBytes {
                throw ZipArchiveError.decompressionFailed(fileName)
            }
            capacity = min(capacity * 2, maxUncompressedBytes)
        }

        throw ZipArchiveError.decompressionFailed(fileName)
    }

    private static func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
