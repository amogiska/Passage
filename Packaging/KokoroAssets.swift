import Foundation
import CryptoKit

struct KokoroAssets: Decodable {
    let revision:String
    let files:[Asset]
    struct Asset: Decodable {
        let remote:String
        let path:String
        let digest:String
        let converted:String?
        let size:Int
        private func hash(_ data:Data) -> String {
            SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        }
        func local(_ root:URL) -> Data? {
            guard let data = try? Data(contentsOf:root.appendingPathComponent(path),options:.mappedIfSafe),
                  hash(data) == (converted ?? digest) else { return nil }
            return data
        }
        func decode(_ data:Data) throws -> Data {
            let error = InstallFailure("Kokoro verification failed for "+remote+". Retry setup.")
            guard data.count == size, hash(data) == digest else { throw error }
            guard let converted else { return data }
            // Kokoro v1.0 voice packs are indexed by phoneme count.
            guard let json = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw error }
            var values = [Float]()
            values.reserveCapacity(510*256)
            for i in 1...510 {
                guard let row = json[String(i)] as? [NSNumber], row.count == 256 else { throw error }
                values.append(contentsOf:row.map(\.floatValue))
            }
            let flat = values.withUnsafeBytes { Data($0) }
            guard hash(flat) == converted else { throw error }
            return flat
        }
    }
    static func read(_ resources:URL) throws -> Self {
        let data = try Data(contentsOf:resources.appendingPathComponent("kokoro.json"))
        let manifest = try JSONDecoder().decode(Self.self,from:data)
        guard manifest.files.count == 61, manifest.files.allSatisfy({ item in
            [item.path,item.remote].allSatisfy { !$0.contains("..") && !$0.hasPrefix("/") }
        }) else { throw InstallFailure("Invalid Kokoro manifest.") }
        return manifest
    }
    func needed(_ plan:InstallPlan) -> Int {
        files.reduce(0) { sum,file in
            sum + (file.local(plan.runtime) == nil && file.local(plan.cache) == nil ? file.size : 0)
        }
    }
}
