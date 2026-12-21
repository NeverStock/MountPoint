// SPDX-License-Identifier: GPL-2.0-or-later
// Build with BRIDGE_IMAGE_TEST and the controller sources. Only a disposable
// GPT image with the given partition UUID is eligible. No physical media.
import Foundation

struct ImageFailure: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

@main struct RemountTest {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3, let uuid = UUID(uuidString: args[2]) else {
            throw ImageFailure("Pass an NTFS image partition and its UUID")
        }
        let id = args[1]
        let disk = try Disk.from(id)
        guard !disk.physical, disk.bus == "Disk Image", disk.partition == uuid,
              let number = UInt64(disk.token), disk.matches() else {
            throw ImageFailure("Wrong test image")
        }
        // A stale guard must never block a new disk that reused this BSD name.
        guard let stale = NativeMountGuard(id: id, token: String(number + 1)) else {
            throw ImageFailure("Guard unavailable")
        }
        defer { stale.end() }
        _ = try run("/usr/sbin/diskutil", ["unmount", id])
        guard disk.restore() else { throw ImageFailure("Stale guard blocked mount") }
        stale.end()
        let current = try Disk.from(id)
        guard current.token == disk.token else { throw ImageFailure("Image changed") }
        var failure: Error?
        let result = try current.serve(ready: { path, _ in
            defer { _ = try? run("/sbin/umount", [path.path]) }
            do {
                for _ in 0..<2 {
                    guard disk.matches(),
                          (try? run("/usr/sbin/diskutil", ["mount", "readOnly", id])) == nil,
                          (try Disk.describe(id)["MountPoint"] as? String ?? "").isEmpty
                    else { throw ImageFailure("Duplicate mount") }
                }
                let file = path.appendingPathComponent(UUID().uuidString)
                let payload = Data("MountPoint".utf8)
                try payload.write(to: file, options: .withoutOverwriting)
                defer { try? FileManager.default.removeItem(at: file) }
                guard try Data(contentsOf: file) == payload else { throw ImageFailure("Readback") }
            } catch { failure = error }
        }, closing: { _ in })
        if let failure { throw failure }
        guard case .ejected = result else { throw ImageFailure("Failed to eject") }
        print("PASS BSD name reuse, duplicate mount veto, readback and eject")
    }
}
