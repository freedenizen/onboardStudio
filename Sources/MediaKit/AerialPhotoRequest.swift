import Foundation

/// The request for an aerial photo as the app sends it (#918, #942), to the one computer it is meant for.
public enum AerialPhotoRequest {
    /// How long a service may send nothing. It is not the time a picture may take: the count begins again with
    /// every bit of it that comes. Of 4,000 × 3,000 pixels Brandenburg's trickles in for 20 to 70 seconds and is
    /// never silent for 3, while Lower Saxony's is drawn for 15 to 18 before any of it is sent (2026-12-22).
    static let longestSilence: TimeInterval = 90

    /// Keeps no cookies and no copy of the answers, in memory either: the photo has a folder of its own, and what was
    /// said to one key is not the answer to the next (#942).
    static let configuration: URLSessionConfiguration = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return configuration
    }()
    private static let session = URLSession(configuration: configuration)

    /// What the service said and its status.
    public static func answer(to request: URLRequest) async throws -> AerialPhotoFetcher.Answer {
        try await answer(to: request, through: session)
    }

    /// The same, through a session a test may have made of `configuration` with nothing leaving the Mac.
    static func answer(to request: URLRequest, through session: URLSession) async throws -> AerialPhotoFetcher.Answer {
        var request = request
        request.timeoutInterval = longestSilence
        do {
            let (data, response) = try await session.data(for: request, delegate: SameHost())
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw withoutAddress(error)
        }
    }

    /// What went wrong and not what was asked for: the system's own error carries the whole address, and a publisher
    /// may take the driver's key nowhere else.
    static func withoutAddress(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        return (error as? URLError).map { URLError($0.code) } ?? URLError(.unknown)
    }

    /// Keeps a request at the computer it was meant for: a service that sends it on to another would have the box,
    /// and with it a key (#942), go somewhere the user guide does not name. The answer is then the redirection,
    /// which is a failure.
    final class SameHost: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            let (asked, next) = (task.originalRequest?.url, request.url)
            let isSame = next?.scheme == "https" && next?.host() == asked?.host() && next?.port == asked?.port
            return isSame ? request : nil
        }
    }
}
