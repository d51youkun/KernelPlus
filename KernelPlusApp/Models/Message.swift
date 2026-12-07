import Foundation
struct Message: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case system, user, assistant }
    var id: UUID = UUID()
    var role: Role
    var content: String
    var date: Date = Date()
    /// Generated-image attachment (file name in ChatImages), if any.
    var imageFileName: String? = nil
}
