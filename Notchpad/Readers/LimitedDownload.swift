import Foundation

/// Downloads with a size limit, so a wrong or hostile address can't fill the memory.
enum LimitedDownload {
    enum Failure: Error { case tooLarge }

    /// At most a minute in total, however slowly the server answers.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }()

    static func data(for request: URLRequest, limit: Int) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        if response.expectedContentLength > Int64(limit) { bytes.task.cancel(); throw Failure.tooLarge }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > limit { bytes.task.cancel(); throw Failure.tooLarge }
        }
        return (data, response)
    }

    /// The same, for code that already runs on a background queue and waits.
    static func waitForData(from url: URL, limit: Int) -> Data? {
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            box.data = try? await data(for: URLRequest(url: url), limit: limit).0
            done.signal()
        }
        done.wait()
        return box.data
    }

    private final class Box: @unchecked Sendable { var data: Data? }
}
