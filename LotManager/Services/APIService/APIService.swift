import Foundation

/// rotation-planner APIレスポンス: ほ場
struct FieldResponse: Codable, Sendable, Identifiable {
    let id: Int
    let fieldCode: String
    let fieldName: String?
    let areaHa: Double?
    let ownerName: String?

    enum CodingKeys: String, CodingKey {
        case id
        case fieldCode = "field_code"
        case fieldName = "field_name"
        case areaHa = "area_ha"
        case ownerName = "owner_name"
    }
}

/// GPS→ほ場マッチング結果
struct FieldMatchResponse: Codable, Sendable {
    let fieldId: Int?
    let fieldCode: String?
    let fieldName: String?
    let distance: Double?

    enum CodingKeys: String, CodingKey {
        case fieldId = "field_id"
        case fieldCode = "field_code"
        case fieldName = "field_name"
        case distance
    }
}

/// rotation-planner API クライアント
final class APIService: Sendable {
    static let shared = APIService()

    private let baseURL = "http://192.168.15.14:8000/api"
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        session = URLSession(configuration: config)
    }

    /// ほ場一覧取得
    func fetchFields() async throws -> [FieldResponse] {
        let url = URL(string: "\(baseURL)/fields")!
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw APIError.serverError
        }
        return try JSONDecoder().decode([FieldResponse].self, from: data)
    }

    /// GPS座標→ほ場候補マッチング
    func matchField(lat: Double, lon: Double) async throws -> FieldMatchResponse {
        let url = URL(string: "\(baseURL)/gps/match-field")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = ["lat": lat, "lon": lon]
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw APIError.serverError
        }
        return try JSONDecoder().decode(FieldMatchResponse.self, from: data)
    }
}

enum APIError: LocalizedError {
    case serverError
    case noMatch

    var errorDescription: String? {
        switch self {
        case .serverError: "サーバーとの通信に失敗しました"
        case .noMatch: "該当するほ場が見つかりません"
        }
    }
}
