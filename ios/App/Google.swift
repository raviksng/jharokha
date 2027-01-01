import AuthenticationServices
import CryptoKit
import UIKit

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
private func base64url(_ bytes: Data) -> String {
  bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(
    of: "/", with: "_"
  ).replacingOccurrences(of: "=", with: "")
}
private func form(_ fields: [String: String]) -> String {
  fields.map { key, value in
    key + "="
      + (value.addingPercentEncoding(
        withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~")))
        ?? "")
  }.joined(separator: "&")
}
@MainActor final class Google: NSObject, ASWebAuthenticationPresentationContextProviding {
  static let pickerScope = "https://www.googleapis.com/auth/photospicker.mediaitems.readonly"
  static let framesScope = "https://www.googleapis.com/auth/photoslibrary.appendonly"
  static let shared = Google()
  private var session: ASWebAuthenticationSession?
  private let network: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.httpCookieStorage = nil
    c.urlCache = nil
    c.urlCredentialStorage = nil
    c.timeoutIntervalForRequest = 35
    return URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
  }()
  var client: String { Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String ?? "" }
  var configured: Bool { client.hasSuffix(".apps.googleusercontent.com") }
  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
      ?? UIWindow()
  }
  struct Account {
    let sub: String
    let email: String
    let token: String
  }
  func login(scope: String = "") async throws -> Account {
    guard configured else {
      throw Problem.issue("Add your Google iOS client ID in Xcode to enable sign-in.")
    }
    guard session == nil else { throw Problem.issue("Sign-in already in progress.") }
    let scheme = client.split(separator: ".").reversed().joined(separator: ".")
    let redirect = scheme + ":/oauth2redirect"
    let verifier = base64url(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
    let state = UUID().uuidString
    let params = [
      "client_id": client, "redirect_uri": redirect, "response_type": "code",
      "scope": scope.isEmpty ? "openid email" : "openid email " + scope, "state": state,
      "code_challenge": challenge, "code_challenge_method": "S256", "prompt": "select_account",
    ]
    guard let url = URL(string: "https://accounts.google.com/o/oauth2/v2/auth?" + form(params))
    else { throw Problem.issue("Check Google configuration.") }
    defer { session = nil }
    let callback: URL = try await withCheckedThrowingContinuation { continuation in
      let auth = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { u, _ in
        if let u {
          continuation.resume(returning: u)
        } else {
          continuation.resume(throwing: Problem.issue("Sign-in cancelled."))
        }
      }
      auth.presentationContextProvider = self
      auth.prefersEphemeralWebBrowserSession = true
      session = auth
      if !auth.start() { continuation.resume(throwing: Problem.issue("Sign-in could not start.")) }
    }
    let parts = URLComponents(url: callback, resolvingAgainstBaseURL: false)
    func field(_ key: String) -> String? { parts?.queryItems?.first { $0.name == key }?.value }
    guard callback.scheme == scheme, callback.host == nil, callback.path == "/oauth2redirect",
      field("state") == state, let code = field("code")
    else { throw Problem.issue("Invalid sign-in response.") }
    let body = form([
      "client_id": client, "code": code, "code_verifier": verifier,
      "grant_type": "authorization_code", "redirect_uri": redirect,
    ])
    let token = try await json(
      "https://oauth2.googleapis.com/token", nil, Data(body.utf8),
      "application/x-www-form-urlencoded")
    guard let access = token["access_token"] as? String else {
      throw Problem.issue("Sign-in failed.")
    }
    let profile = try await json("https://openidconnect.googleapis.com/v1/userinfo", access)
    guard let sub = profile["sub"] as? String, !sub.isEmpty,
      let email = profile["email"] as? String, profile["email_verified"] as? Bool == true
    else { throw Problem.issue("A verified Google account is required.") }
    return Account(sub: sub, email: email, token: access)
  }
  private func fetch(
    _ address: String, _ token: String?, _ body: Data? = nil, _ mime: String = "application/json",
    _ headers: [String: String] = [:], method: String? = nil
  ) async throws -> Data {
    guard let u = URL(string: address), let host = u.host, u.scheme == "https", u.user == nil,
      u.password == nil, u.port == nil,
      [
        "oauth2.googleapis.com", "openidconnect.googleapis.com", "photospicker.googleapis.com",
        "photoslibrary.googleapis.com",
      ].contains(host) || (host.hasSuffix(".googleusercontent.com") && body == nil && method == nil)
    else { throw Problem.issue("Blocked an unexpected destination.") }
    var req = URLRequest(url: u)
    req.httpMethod = method ?? (body == nil ? "GET" : "POST")
    if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    if let body {
      req.httpBody = body
      req.setValue(mime, forHTTPHeaderField: "Content-Type")
    }
    for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
    let (data, response) = try await network.data(for: req)
    guard let r = response as? HTTPURLResponse, (200...299).contains(r.statusCode),
      data.count < 80_000_000
    else { throw Problem.issue("Google declined the request. Check consent and API access.") }
    return data
  }
  private func json(
    _ address: String, _ token: String?, _ body: Data? = nil, _ mime: String = "application/json"
  ) async throws -> [String: Any] {
    let data = try await fetch(address, token, body, mime)
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw Problem.issue("Invalid Google response.")
    }
    return object
  }
  let picker = "https://photospicker.googleapis.com/v1/"
  func begin(_ account: Account) async throws -> (String, URL) {
    let session = try await json(
      picker + "sessions", account.token, Data(#"{"pickingConfig":{"maxItemCount":"100"}}"#.utf8))
    guard let id = session["id"] as? String, let link = session["pickerUri"] as? String,
      let url = URL(string: link), url.scheme == "https", url.host == "photos.google.com"
    else { throw Problem.issue("Could not open Google Photos.") }
    return (id, url)
  }
  func receive(_ id: String, _ account: Account, add: (Data, Date?) async throws -> Void)
    async throws
  {
    let target = picker + "sessions/" + id
    let info = try await json(target, account.token)
    guard info["mediaItemsSet"] as? Bool == true else {
      throw Problem.issue("Finish choosing photos in Google Photos, then try again.")
    }
    var fields = ["sessionId": id, "pageSize": "50"]
    repeat {
      let page = try await json(picker + "mediaItems?" + form(fields), account.token)
      for row in page["mediaItems"] as? [[String: Any]] ?? [] {
        guard row["type"] as? String == "PHOTO", let media = row["mediaFile"] as? [String: Any],
          let url = media["baseUrl"] as? String, let host = URL(string: url)?.host,
          host.hasSuffix(".googleusercontent.com")
        else { continue }
        let raw = try await fetch(url + "=w1800-h1800", account.token)
        let date = ISO8601DateFormatter().date(from: row["createTime"] as? String ?? "")
        try await add(raw, date)
      }
      fields["pageToken"] = page["nextPageToken"] as? String
    } while fields["pageToken"]?.isEmpty == false
    _ = try? await fetch(target, account.token, method: "DELETE")
  }
  let library = "https://photoslibrary.googleapis.com/v1/"
  func createAlbum(_ title: String, _ account: Account) async throws -> String {
    let response = try await json(
      library + "albums", account.token,
      JSONSerialization.data(withJSONObject: ["album": ["title": title]]))
    guard let id = response["id"] as? String else {
      throw Problem.issue("Couldn’t create an album.")
    }
    return id
  }
  func upload(_ bytes: Data, to album: String, account: Account) async throws {
    let raw = try await fetch(
      library + "uploads", account.token, bytes, "application/octet-stream",
      ["X-Goog-Upload-Protocol": "raw", "X-Goog-Upload-Content-Type": "image/jpeg"])
    guard let token = String(data: raw, encoding: .utf8), !token.isEmpty else {
      throw Problem.issue("Google upload failed.")
    }
    let item = ["simpleMediaItem": ["uploadToken": token, "fileName": "Jharokha.jpg"]]
    let payload: [String: Any] = ["albumId": album, "newMediaItems": [item]]
    let result = try await json(
      library + "mediaItems:batchCreate", account.token,
      JSONSerialization.data(withJSONObject: payload))
    guard let rows = result["newMediaItemResults"] as? [[String: Any]],
      let media = rows.first?["mediaItem"] as? [String: Any], media["id"] is String
    else { throw Problem.issue("Google didn’t confirm this photo.") }
  }
}
