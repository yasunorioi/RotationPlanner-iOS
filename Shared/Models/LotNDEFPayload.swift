import Foundation

/// NFC NDEFに格納するロット引渡しデータ
/// iPhone → NFCタグ → iPad で受け渡し
struct LotNDEFPayload: Codable, Sendable {
    let lotId: Int64
    let ownerName: String
    let ownerCode: String?
    let truckName: String
    let cropType: String?
    let cropYear: Int?
    let fields: [FieldInfo]
    let confirmedAt: String?
    let sessionId: String

    struct FieldInfo: Codable, Sendable {
        let fieldId: Int?
        let fieldCode: String?
        let fieldName: String?
    }

    /// JSONエンコード（NDEFレコードに書き込み用）
    func encode() throws -> Data {
        try JSONEncoder().encode(self)
    }

    /// JSONデコード（NFCタグ読み取り用）
    static func decode(from data: Data) throws -> LotNDEFPayload {
        try JSONDecoder().decode(LotNDEFPayload.self, from: data)
    }
}
