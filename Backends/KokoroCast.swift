import Foundation
enum KokoroCast {
    // Keep slot numbers stable in saved casts. Slot zero is narration.
    static let ids = ["af_heart","af_bella","am_michael","af_nova","bm_george","bf_emma","am_fenrir","af_sarah","am_puck"]
    static let names = ids.map { $0.dropFirst(3).capitalized }
}
