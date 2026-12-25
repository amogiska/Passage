import Foundation

struct Utterance: Codable, Equatable {
    let text:String
    var tailMS:Int = 235
    var role:Int = 0
    var profile:Int? = nil
    var tone = "neutral"
}
struct Rendered: Codable {
    let wav:Data
    let starts:[Double]
    let voice:String
    let attempt:Int?
}
