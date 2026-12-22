import Foundation

/// 外部参照は取得しない。pathとexternalTargetを混同しない。
public struct PartReference: Sendable, Equatable, Codable {
    public var relationshipID: String
    public var path: String?
    public var externalTarget: String?
    public init(relationshipID: String, path: String? = nil, externalTarget: String? = nil) { self.relationshipID = relationshipID; self.path = path; self.externalTarget = externalTarget }
}
