import Foundation

/// The request for an aerial photo as the app sends it (#918, #942), to the one computer it is meant for.
public enum AerialPhotoRequest {
    /// How long a service may send nothing. It is not the time a picture may take: the count begins again with
    /// every bit of it that comes. Of 4,000 × 3,000 pixels Brandenburg's trickles in for 20 to 70 seconds and is
    /// never silent for 3, while Lower Saxony's is drawn for 15 to 18 before any of it is sent (2026-12-22).
    static let longestSilence: TimeInterval = 90

    /// Keeps no cookies and no copy of the answers: the photo has a folder of its own.
    private static let session = URLSession(configuration: .ephemeral)

    /// What the service said and its status.
    public static func answer(to url: URL) async throws -> AerialPhotoFetcher.Answer {
        let (data, response) = try await session.data(
            for: URLRequest(url: url, timeoutInterval: longestSilence), delegate: SameHost())
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Keeps a request at the computer it was meant for: a service that sends it on to another would have the
    /// box go somewhere the user guide does not name. The answer is then the redirection, which is a failure.
    final class SameHost: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            let isSame = request.url?.scheme == "https" && request.url?.host() == task.originalRequest?.url?.host()
            return isSame ? request : nil
        }
    }
}
