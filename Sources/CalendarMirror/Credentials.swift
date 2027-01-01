import Foundation

struct OAuthClient: Codable, Equatable {
  let clientId: String
  let clientSecret: String
}

struct Credentials: Codable, Equatable {
  let client: OAuthClient
  let refreshToken: String
}

extension OAuthClient {
  init(contentsOf file: URL) throws(Failure) {
    struct ClientFile: Decodable {
      let installed: OAuthClient
    }
    do {
      let data = try Data(contentsOf: file)
      self = try JSONDecoder.snakeCase.decode(ClientFile.self, from: data).installed
    } catch is DecodingError {
      throw Failure(
        reason: "\(file.path) isn't the file of a Google client of the type \"Desktop app\". "
          + "Create one at https://console.cloud.google.com/auth/clients and download its file "
          + "right then, because Google offers it only once.")
    } catch {
      throw Failure(reason: "\(file.path) can't be read: \(error.localizedDescription)")
    }
  }

  fileprivate func requestToken<Tokens: Decodable>(
    for grant: [String: String], from google: Google
  ) async throws(Failure) -> Tokens {
    let client = ["client_id": clientId, "client_secret": clientSecret]
    let response = try await google.send(
      method: .post, url: URL(staticString: "https://oauth2.googleapis.com/token"),
      body: .form(grant.merging(client) { $1 }))
    switch response {
    case .success(let data):
      do {
        return try JSONDecoder.snakeCase.decode(Tokens.self, from: data)
      } catch {
        throw Failure(reason: "Google's answer to the sign-in can't be read: \(error)")
      }
    case .refused(400, let message):
      throw Failure(
        reason: "Sign in again with \"calendar-mirror signin\". "
          + "Google doesn't accept the sign-in: \(message)")
    case .refused(401, let message):
      throw Failure(
        reason: "Sign in with \"calendar-mirror signin FILE\", where FILE is the file of a new "
          + "Google client. Google doesn't accept the current one: \(message)")
    case .refused(_, let message), .overloaded(let message):
      throw Failure(reason: "Google refused the sign-in: \(message)")
    }
  }
}

extension Credentials {
  init(client: OAuthClient, grant: [String: String], from google: Google) async throws(Failure) {
    struct Tokens: Decodable {
      let refreshToken: String
    }
    let tokens: Tokens = try await client.requestToken(for: grant, from: google)
    self.init(client: client, refreshToken: tokens.refreshToken)
  }

  func accessToken(from google: Google) async throws(Failure) -> String {
    struct Tokens: Decodable {
      let accessToken: String
    }
    let grant = ["grant_type": "refresh_token", "refresh_token": refreshToken]
    let tokens: Tokens = try await client.requestToken(for: grant, from: google)
    return tokens.accessToken
  }
}
