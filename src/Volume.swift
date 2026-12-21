// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import AppKit
import Darwin
import IOKit

let engine = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/BridgeEngine")
func run(_ file: String, _ arguments: [String]) throws -> Data {
    let job = Process(), pipe = Pipe()
    job.executableURL = URL(fileURLWithPath: file)
    job.arguments = arguments
    job.standardOutput = pipe
    job.standardError = FileHandle.nullDevice
    job.standardInput = FileHandle.nullDevice
    try job.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    job.waitUntilExit()
    guard job.terminationStatus == 0 else { throw Failure(.commandFailed,job.executableURL!.lastPathComponent) }
    return data
}

// Presentation only. These hints never participate in card authorization.
enum MediaIcon:String, Codable {
    case sd, removable, external, image
    static func select(bus:String,removable:Bool,hardware:String) -> MediaIcon {
        if bus == "Disk Image" {return .image}
        if bus == "Secure Digital" {return .sd}
        // Some USB readers identify their medium. Never inspect the user's volume label.
        if bus == "USB" && removable &&
            hardware.range(of:#"(?i)\b(?:micro[ -]?)?SD(?:XC|HC|[/ -]MMC|[ -]?card|[ -]?reader)\b|\bsecure digital\b"#,options:.regularExpression) != nil {
            return .sd
        }
        return removable ? .removable : .external
    }
    func symbol(filled:Bool) -> String {
        let base:String
        switch self {
        case .sd: base="sdcard"
        case .removable: base="externaldrive.connected.to.line.below"
        case .external: base="externaldrive"
        case .image: base="opticaldisc"
        }
        return filled ? base+".fill" : base
    }
}

struct Disk: Identifiable, Equatable, Codable {
    let id: String, token: String, bus: String, name: String, mount: String
    let size: Int64, free: Int64
    let partition: UUID?
    let physical: Bool, removable: Bool
    var volumeUUID:UUID? = nil
    var partitionFamily:String? = nil
    var hardwareName:String = ""
    var family:String? = nil
    var hasWriteAccess=true
    var readOnly=false
    var foreign:Bool {family != nil}
    var format:String {family ?? "NTFS"}
    var mediaIcon:MediaIcon { .select(bus:bus,removable:removable,hardware:hardwareName) }
    var isSD: Bool { physical && removable && bus=="Secure Digital" }
    // Freeze the generated Finder name when starting a session. Its path is
    // also checked on ejection and must survive live language changes.
    var namingLanguage: Language? = nil
    private var generatedTitle: Bool {
        isSD && (name.isEmpty || ["UNTITLED","NO NAME","UNTITLED NTFS"].contains(name.uppercased()))
    }
    var choice: String {
        if foreign {return format+"  "+amount(size)+"  "+id}
        let description = generatedTitle ? title : title+"  "+amount(size)
        return description+"  "+id
    }
    var title: String {
        if generatedTitle {
            let family = size > 32_000_000_000 && size <= 2_000_000_000_000 ? "SDXC" : "SD"
            return "\(family) \(max(1,(size+500_000_000)/1_000_000_000)) \((namingLanguage ?? .current).text(.gb))"
        }
        return name.isEmpty ? URL(fileURLWithPath:mount).lastPathComponent : name
    }
    var medium: String {
        switch bus {
        case "Disk Image": return tr(.image)
        case "Secure Digital": return tr(.sd)
        default: return bus
        }
    }
    var label: String {
        let chars = title.unicodeScalars.map { ch -> String in
            if CharacterSet.alphanumerics.contains(ch) || "-_ ".unicodeScalars.contains(ch) { return String(ch) }
            return "_"
        }.joined().trimmingCharacters(in:.whitespaces)
        return String((chars.isEmpty ? (namingLanguage ?? .current).text(.disk) : chars).prefix(30)) + " " + format
    }
    static func describe(_ id: String) throws -> [String:Any] {
        let data = try run("/usr/sbin/diskutil", ["info","-plist",id])
        guard let info = try PropertyListSerialization.propertyList(from: data, format:nil) as? [String:Any],
              info["DeviceIdentifier"] as? String == id else { throw Failure(.noID) }
        return info
    }
    static func identify(_ id: String) throws -> String {
        guard id.utf8.count<=24, id.range(of:"^disk[0-9]+(s[0-9]+)?$",options:.regularExpression) != nil,
              let match=IOBSDNameMatching(kIOMainPortDefault,0,id) else {throw Failure(.verify)}
        let media=IOServiceGetMatchingService(kIOMainPortDefault,match)
        guard media != 0 else {throw Failure(.verify)}
        defer {IOObjectRelease(media)}
        var token:UInt64=0
        guard IOObjectConformsTo(media,"IOMedia") != 0,
              IORegistryEntryGetRegistryEntryID(media,&token)==KERN_SUCCESS,token>0 else {throw Failure(.verify)}
        return String(token)
    }
    // macOS may give VirtualOrPhysical only on the whole disk, especially
    // for the built-in SDXC reader. Never infer physical media from a missing key.
    static func mediaType(_ d:[String:Any], load:(String)throws->[String:Any]) throws -> String? {
        if let kind=d["VirtualOrPhysical"] as? String { return kind }
        guard let id=d["DeviceIdentifier"] as? String, let parent=d["ParentWholeDisk"] as? String,
              parent.range(of:"^disk[0-9]+$",options:.regularExpression) != nil,
              id.hasPrefix(parent+"s") else { return nil }
        let root=try load(parent)
        guard root["DeviceIdentifier"] as? String == parent, root["WholeDisk"] as? Bool == true,
              root["BusProtocol"] as? String == d["BusProtocol"] as? String,
              root["OSInternalMedia"] as? Bool != true else { return nil }
        return root["VirtualOrPhysical"] as? String
    }
    static func from(_ bsd: String) throws -> Disk {
        let t = try identify(bsd), d = try describe(bsd)
        var rootInfo:[String:Any]?
        let media=try mediaType(d,load:{ parent in
            let info=try Disk.describe(parent)
            rootInfo=info
            return info
        })
        let hardware=(rootInfo?["MediaName"] as? String) ?? (d["MediaName"] as? String) ?? ""
        let removable=d["RemovableMedia"] as? Bool == true || d["Removable"] as? Bool == true
        guard let bus=d["BusProtocol"] as? String, d["FilesystemType"] as? String == "ntfs",
              d["OSInternalMedia"] as? Bool != true,
              d["Internal"] as? Bool == false || (bus=="Secure Digital" && removable),
              media=="Physical" || bus=="Disk Image",
              let m = d["MountPoint"] as? String, m.hasPrefix("/Volumes/"),
              let size = d["Size"] as? Int64, size>0, t == (try identify(bsd))
        else { throw Failure(.unsupported) }
        guard d["WritableVolume"] as? Bool == false else { throw Failure(.already) }
        return Disk(id:bsd, token:t, bus:bus, name:d["VolumeName"] as? String ?? "", mount:m, size:size, free:d["FreeSpace"] as? Int64 ?? -1,
                    partition:(d["DiskUUID"] as? String).flatMap(UUID.init(uuidString:)), physical:media=="Physical", removable:removable, volumeUUID:(d["VolumeUUID"] as? String).flatMap(UUID.init(uuidString:)), hardwareName:hardware,hasWriteAccess:d["WritableMedia"] as? Bool == true)
    }
    #if BRIDGE_IMAGE_TEST
    static var testPartition:UUID?
    #endif
    static func scan() throws -> [Disk] {
        // Snapshot cached mount metadata only. Never query a disconnected
        // filesystem or run a subprocess just to find out nothing is attached.
        let ids:[String] = try withMounts { mounts in
            mounts.compactMap { entry in
                guard entry.f_flags & UInt32(MNT_RDONLY) != 0, field(entry.f_fstypename)=="ntfs" else {return nil}
                let node=field(entry.f_mntfromname)
                guard node.hasPrefix("/dev/disk") else {return nil}
                return String(node.dropFirst(5))
            }
        }
        var disks:[Disk] = []
        var unavailable:Error?
        for id in ids {
            do { disks.append(try from(id)) } catch { unavailable=error }
        }
        #if BRIDGE_IMAGE_TEST
        #if BRIDGE_GUEST_TEST
        disks=Partition.list().map(Disk.init(partition:)).filter {
            $0.bus=="Disk Image" && !$0.physical && testPartition != nil && $0.partition==testPartition
        }
        #else
        disks=disks.filter { $0.bus=="Disk Image" && !$0.physical && $0.name=="MPTrial" && testPartition != nil && $0.partition==testPartition }
        #endif
        #else
        disks.append(contentsOf:Partition.list().map(Disk.init(partition:)))
        #endif
        if disks.isEmpty, let e=unavailable { throw e }
        return disks
    }
    func matches() -> Bool { (try? Disk.identify(id)) == token }
    func restore() -> Bool {
        guard matches(), let d = try? Disk.describe(id) else { return false }
        if let m = d["MountPoint"] as? String, !m.isEmpty { return d["WritableVolume"] as? Bool == false }
        guard matches() else { return false }
        return (try? run("/usr/sbin/diskutil",["mount","readOnly",id])) != nil
    }
    func approved() -> Bool {
        guard physical, bus != "Disk Image", matches() else {return false}
        let client=foreign ? engine.deletingLastPathComponent().appendingPathComponent("LinuxVolume") : engine
        return (try? run(client.path,["--service-check",id])) != nil && matches()
    }
    static func diagnostic(_ status: Int32) -> Failure {
        switch status {
        case 13,14,15,17,18,46: return Failure(.ntfsCheck)
        case 41,43,45: return Failure(.wrongDevice)
        case 19,44: return Failure(.denied)
        case 21,42,48: return Failure(.mountFailed)
        case 54: return Failure(.fullAccess)
        case 51: return Failure(.serviceOffline)
        case 52,55: return Failure(.wrongCard)
        case 53: return Failure(.cardBusy)
        case 56: return Failure(.occupiedPath)
        case 49: return Failure(.writeFailed)
        default: return Failure(.sessionFailed,String(status))
        }
    }
    // Inspect the kernel's mount table without touching a disconnected filesystem.
    // Pin the FSKit session URL, owner, fsid and private mount path.
    struct Published:Equatable {
        let path:String, node:String, media:String
        let fs0:Int32, fs1:Int32
    }
    private static func field<T>(_ value:T) -> String {
        withUnsafeBytes(of:value) { String(decoding:$0.prefix(while:{$0 != 0}),as:UTF8.self) }
    }
    private static func withMounts<T>(_ body:(UnsafeBufferPointer<statfs>)->T) throws -> T {
        var base:UnsafeMutablePointer<statfs>?
        let count=getmntinfo_r_np(&base,MNT_NOWAIT)
        guard count>0, let mounts=base else {throw Failure(.listFailed)}
        defer { Darwin.free(mounts) }
        return body(UnsafeBufferPointer(start:mounts,count:Int(count)))
    }
    private static func mountedAt(_ path:String) throws -> statfs? {
        try withMounts { entries in entries.first { field($0.f_mntonname)==path } }
    }
    static let sidebarPath="/Volumes/MountPoint"
    // Automatic SD sessions use a new empty directory. Never cover anything
    // that was already present, including an empty user directory or symlink.
    static func preflightPlace() throws {
        guard try mountedAt(sidebarPath)==nil else {throw Failure(.busy)}
        var st=stat()
        guard lstat(sidebarPath,&st) == -1, errno==ENOENT else {throw Failure(.occupiedPath)}
    }
    static func pinPlace() throws -> String {
        guard try mountedAt(sidebarPath)==nil else {throw Failure(.busy)}
        let fd=open(sidebarPath,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW_ANY)
        guard fd>=0 else {throw Failure(.directory)}
        defer {close(fd)}
        var st=stat(),parent=stat()
        let dir=URL(fileURLWithPath:sidebarPath).deletingLastPathComponent()
        guard lstat(dir.path,&parent)==0,parent.st_mode & S_IFMT == S_IFDIR,
              fstat(fd,&st)==0, st.st_dev==parent.st_dev, st.st_uid==getuid(),st.st_ino>0,
              st.st_mode & 0o7777 == 0o700,
              try FileManager.default.contentsOfDirectory(atPath:sidebarPath).isEmpty else {throw Failure(.occupiedPath)}
        return String(st.st_ino)
    }
    private static let ftPrefix = "/private/tmp/MP-FSKit-"
    private static func freshRoot() throws -> URL {
        var template = (ftPrefix+"XXXXXXXX").utf8CString
        guard let path=template.withUnsafeMutableBufferPointer({ mkdtemp($0.baseAddress!).map { String(cString:$0) } }) else {throw Failure(.directory)}
        return URL(fileURLWithPath:path,isDirectory:true)
    }
    static func checkEventAccess() throws {
        let view=engine.deletingLastPathComponent().appendingPathComponent("FinderVolume")
        guard (try? run(view.path,["--check-socket"])) != nil else {throw Failure(.eventAccess)}
    }
    static let moduleID = "org.fuset.fskit-srv.module"
    static let systemExtension = "/Applications/fuse-t.app/Contents/Extensions/FskitSrvModule.appex"
    static let previousExtension = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Applications/MountPoint Lab/fuse-t.app/Contents/Extensions/FskitSrvModule.appex").path

    // Both clients use the same signed protocol. Accept only tested builds,
    // including the previous private install during a local migration.
    static func verifiedModule() throws -> String {
        let rule = #"anchor apple generic and identifier "org.fuset.fskit-srv.module" and certificate leaf[subject.OU] = "6DY7Z4SVDZ" and (cdhash H"0015bc081b9df2752e761467a43733cb0eed4a84" or cdhash H"41d108c398fd467e90d1244c8f193ba171b55b38")"#
        for path in [systemExtension,previousExtension] {
            guard URL(fileURLWithPath:path).resolvingSymlinksInPath().path == path else {continue}
            if (try? run("/usr/bin/codesign",["--verify","--strict","-R="+rule,path])) != nil { return path }
        }
        throw Failure(.missingFuse)
    }
    static func extensionEnabled(_ module:String) -> Bool {
        guard let data=try? run("/usr/bin/pluginkit",["-m","-i",moduleID,"-v"]) else {return false}
        return String(decoding:data,as:UTF8.self).split(separator:"\n").contains {
            $0.hasPrefix("+") && $0.hasSuffix("\t"+module)
        }
    }
    private static func runtime(_ folder:URL,linux:Bool=false) throws -> [String:String] {
        let contents=Bundle.main.bundleURL.appendingPathComponent("Contents")
        let lib=contents.appendingPathComponent("Frameworks/libfuse-t.dylib")
        let server=contents.appendingPathComponent("Helpers/go-nfsv4")
        let module=try verifiedModule()
        guard extensionEnabled(module) else {throw Failure(.setupExtension)}
        if linux {
            for (url,identifier) in [(lib,"libfuse-t-1"),(server,"go-nfsv4-1")] {
                let req="anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"6DY7Z4SVDZ\""
                guard (try? run("/usr/bin/codesign",["--verify","--strict","-R="+req,url.path])) != nil else {throw Failure(.missingFuse)}
            }
        }
        if !linux {try checkEventAccess()}
        var env=["PATH":"/usr/bin:/bin:/usr/sbin:/sbin","TMPDIR":NSTemporaryDirectory(),"LANG":"en_US.UTF-8",
                "HOME":FileManager.default.homeDirectoryForCurrentUser.path,
                "MP_FTK_DIR":folder.path,"MP_FSKIT_EXTENSION":module]
        if linux {env["FUSE_NFSSRV_PATH"]=server.path}
        return env
    }
    static func published(_ path:String,readOnly:Bool=false) -> Published? {
        snapshot(path, expectedReadOnly:readOnly)
    }
    // On a flag mismatch, retire only our unpublished mount by normal unmount.
    // Do not send a signal to a process serving an active filesystem.
    private static func cancelStartup(_ job:Process, at path:String, deadline:TimeInterval) -> Bool {
        guard ProcessInfo.processInfo.systemUptime >= deadline else {return false}
        do {
            if try mountedAt(path) == nil {
                if job.isRunning {job.terminate()}
                return true
            }
            if let own=snapshot(path,expectedReadOnly:nil),
               snapshot(path,expectedReadOnly:nil)==own,
               (try? run("/sbin/umount",[path])) != nil {return true}
        } catch { /* Unknown state. Never force a busy or unrelated mount. */ }
        return false
    }
    private static func snapshot(_ path:String,expectedReadOnly:Bool?) -> Published? {
        guard path==sidebarPath || (path.hasPrefix(ftPrefix) && path.dropFirst(ftPrefix.count).split(separator:"/").count==2),
              let m=try? mountedAt(path),field(m.f_fstypename)=="fuse-t",m.f_owner==getuid(),
              m.f_flags_ext & UInt32(MNT_EXT_FSKIT) != 0 else {return nil}
        if let readOnly=expectedReadOnly {
            let mask=UInt32(MNT_LOCAL|MNT_DONTBROWSE|MNT_RDONLY|MNT_NODEV|MNT_NOSUID)
            let expected=UInt32(MNT_LOCAL|MNT_NODEV|MNT_NOSUID) | (readOnly ? UInt32(MNT_RDONLY):0)
            guard m.f_flags & mask == expected else {return nil}
        }
        let node=field(m.f_mntfromname)
        guard node.range(of:"^file:///private/tmp/fuset-session-[0-9]+/session[.]json$",options:.regularExpression) != nil else {return nil}
        return Published(path:path,node:node,media:node,fs0:m.f_fsid.val.0,fs1:m.f_fsid.val.1)
    }
    func retireOrphan(_ saved:Published,privatePath:String,backend:Process,view:Process) -> Bool {
        guard !backend.isRunning, saved.node != "/dev/"+id, saved.media != token,
              (saved.path==Self.sidebarPath || URL(fileURLWithPath:saved.path).lastPathComponent==label),view.isRunning else {return false}
        for attempt in 0..<12 {
            guard view.isRunning else {return true}
            do {
                if try Self.mountedAt(saved.path) == nil {return true}
                let gone = try Self.mountedAt(privatePath) == nil
                if Self.published(saved.path)==saved && view.isRunning && !backend.isRunning {
                    // Never force a live volume, the raw partition or a replacement mount.
                    if attempt==0 || gone {
                        let args = attempt==0 ? [saved.path] : ["-f",saved.path]
                        if (try? run("/sbin/umount",args)) != nil {return true}
                    }
                }
            } catch { /* A failed enumeration is not evidence of a missing mount. */ }
            Thread.sleep(forTimeInterval:0.25)
        }
        return false
    }
    private func ejectCard() -> Bool {
        #if BRIDGE_IMAGE_TEST
        guard !physical && bus=="Disk Image" else { return false }
        #else
        guard isSD || (foreign && physical) || (!physical && bus=="Disk Image") else { return false }
        #endif
        guard let uuid=partition, matches(), let d=try? Disk.describe(id),
              d["BusProtocol"] as? String==bus, d["DiskUUID"] as? String==uuid.uuidString,
              d["Size"] as? Int64==size, (d["MountPoint"] as? String ?? "").isEmpty,
              let parent=d["ParentWholeDisk"] as? String, id.hasPrefix(parent+"s"),
              let raw=try? run("/usr/sbin/diskutil",["list","-plist",parent]),
              let list=try? PropertyListSerialization.propertyList(from:raw,format:nil) as? [String:Any],
              let all=list["AllDisks"] as? [String], all == [parent,id], matches() else {return false}
        return (try? run("/usr/sbin/diskutil",["eject",id])) != nil
    }
    #if BRIDGE_IMAGE_TEST
    static let simulateLoss=Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("simulate-device-loss")
    #endif
    private func serveLinux(service:Bool,ready notify:(URL,Published)->Void,closing:(Bool)->Void) throws -> Completion {
        guard let part=Partition(id), String(part.token)==token,part.size==size,part.uuid==partition,
              part.family==family, readOnly || part.writable else {throw Failure(.changed)}
        let folder=try Self.freshRoot()
        var mountDir:URL?
        defer { if let dir=mountDir {_ = rmdir(dir.path)};_ = rmdir(folder.path) }
        let job=Process(), output=Pipe()
        job.executableURL=engine.deletingLastPathComponent().appendingPathComponent("LinuxVolume")
        job.environment=try Self.runtime(folder,linux:true)
        job.arguments=[id,token,String(size),readOnly ? "ro":"rw"] + (service ? ["--service"] : [])
        job.standardInput=FileHandle.nullDevice;job.standardError=FileHandle.nullDevice
        job.standardOutput=output
        try job.run()
        let data=output.fileHandleForReading.availableData
        let fs=String(decoding:data,as:UTF8.self).trimmingCharacters(in:.newlines)
        var publishedView:Published?
        if ["ext2","ext3","ext4","Btrfs","XFS","ZFS"].contains(fs) {
            var active=self
            active.family=fs
            let path=folder.appendingPathComponent(active.label,isDirectory:true)
            mountDir=path
            let deadline=ProcessInfo.processInfo.systemUptime+30
            while job.isRunning {
                if let source=Self.published(path.path,readOnly:readOnly) {
                    notify(path,source)
                    publishedView=source
                    break
                }
                if Self.cancelStartup(job,at:path.path,deadline:deadline) {break}
                Thread.sleep(forTimeInterval:0.12)
            }
        }
        #if BRIDGE_UI_TEST
        if !physical, bus=="Disk Image", readOnly, publishedView != nil, job.isRunning,
           ProcessInfo.processInfo.environment["MP_ABORT_RO_IMAGE"]=="1" {
            kill(job.processIdentifier,SIGKILL)
        }
        #endif
        job.waitUntilExit()
        closing(false)
        // A killed FSKit server can leave a disconnected Finder entry.
        // Never force a busy volume. Only the captured virtual mount, whose
        // process is gone and whose root reports ENXIO, can be retired here.
        let connected = publishedView != nil
        if let view=publishedView, !job.isRunning, view.node != "/dev/"+id, view.media != token,
           Self.published(view.path,readOnly:readOnly)==view {
            for _ in 0..<8 {
                guard Self.published(view.path,readOnly:readOnly)==view else {break}
                var st=stat()
                if lstat(view.path,&st) == -1,errno==ENXIO,
                    Self.published(view.path,readOnly:readOnly)==view {
                    _=try? run("/sbin/umount",["-f",view.path])
                    break
                }
                Thread.sleep(forTimeInterval:0.2)
            }
            if Self.published(view.path,readOnly:readOnly)==view {throw Failure(.orphan)}
        }
        guard matches() else {throw Failure(.interrupted)}
        guard job.terminationReason == .exit,job.terminationStatus==0,connected else {
            if job.terminationReason == .exit {
                switch job.terminationStatus {
                case 51...56: throw Self.diagnostic(job.terminationStatus)
                case 19: throw Failure(.denied)
                case 41: throw Failure(.changed)
                case 72: throw Failure(.conflict,name+" "+fs)
                case 73: throw Failure(.finderFailed)
                case 76: throw Failure(.linuxUnsupported)
                default: break
                }
            }
            throw Failure(connected ? .uncertain:.mountFailed)
        }
        if ejectCard() {return .ejected}
        return .detached
    }
    enum Completion { case ejected, readOnly, detached }
    func serve(paired:Bool=false, ready notify: @escaping (URL,Published)->Void,
               closing: @escaping (Bool)->Void) throws -> Completion {
        #if BRIDGE_IMAGE_TEST
        guard !physical && bus=="Disk Image" && !paired else {throw ImageFailure("Test image required")}
        #endif
        if foreign {
            if paired && !approved() {throw Failure(.noService)}
            return try serveLinux(service:paired,ready:notify,closing:closing)
        }
        let current = try Disk.from(id)
        guard token == current.token && size == current.size && mount == current.mount && name == current.name &&
              partition == current.partition && volumeUUID == current.volumeUUID && bus == current.bus && physical == current.physical && removable == current.removable else {
            throw Failure(.changed)
        }
        guard current.hasWriteAccess else {throw Failure(.locked)}
        if paired && !current.approved() {
            throw Failure(.noService)
        }
        let helper=engine.deletingLastPathComponent().appendingPathComponent("FinderVolume")
        let folder=try Self.freshRoot()
        defer { _ = rmdir(folder.path) }
        let usePlace=paired
        if usePlace {try Self.preflightPlace()}
        let publicPath=usePlace ? URL(fileURLWithPath:Self.sidebarPath,isDirectory:true)
                                : folder.appendingPathComponent(label,isDirectory:true)
        defer {if !usePlace {_ = rmdir(publicPath.path)}}
        var viewEnv=try Self.runtime(folder)
        if !usePlace {
            var sb=stat()
            guard lstat(publicPath.path,&sb) != 0 && errno==ENOENT else {throw Failure(.conflict,label)}
        }
        let base = try FileManager.default.url(for:.applicationSupportDirectory, in:.userDomainMask, appropriateFor:nil, create:true)
            .appendingPathComponent("MountPoint FT Lab",isDirectory:true)
        try FileManager.default.createDirectory(at:base, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        let target = base.appendingPathComponent(".session-"+UUID().uuidString,isDirectory:true)
        guard mkdir(target.path,0o700)==0 else { throw Failure(.directory) }
        defer { _ = rmdir(target.path) }
        // Register before unmount to close the unlock/remount race. Keep the
        // guard through the final NTFS flush and physical eject, including
        // startup failures. An intentional read-only fallback needs it lifted.
        guard let protection = NativeMountGuard(id:id, token:token) else {
            throw Failure(.busy)
        }
        defer { protection.end() }
        func restoreReading() -> Bool {
            protection.end()
            return restore()
        }
        guard matches(), (try? run("/usr/sbin/diskutil",["unmount",id])) != nil else {
            throw Failure(.busy)
        }
        let job=Process(), ready=Pipe(), view=Process()
        let childEnded=DispatchSemaphore(value:0)
        job.terminationHandler={ _ in childEnded.signal() }
        view.terminationHandler={ _ in childEnded.signal() }
        var backendLost=false
        let env=["PATH":"/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR":NSTemporaryDirectory(),"LANG":"en_US.UTF-8"]
        job.executableURL=engine
        job.arguments=[id,token,String(size),target.path,label] + (paired ? ["--paired"] : [])
        job.environment=env
        job.standardInput=FileHandle.nullDevice
        job.standardOutput=ready
        job.standardError=FileHandle.nullDevice
        guard matches() else {throw Failure(.lost)}
        do { try job.run() } catch { _=restoreReading(); throw error }
        let mounted=String(decoding:ready.fileHandleForReading.readData(ofLength:6),as:UTF8.self)=="READY\n"
        var connected=false, viewStatus:Int32=73
        var placeFailure:Failure?
        if mounted {
            // A denied location must still close the private engine normally.
            if usePlace {
                do {viewEnv["MP_SESSION_INODE"]=try Self.pinPlace()}
                catch {placeFailure=(error as? Failure) ?? Failure(.directory)}
            }
            view.executableURL=helper
            #if BRIDGE_IMAGE_TEST
            // Exercise the same icon layer using only a disposable image.
            let icon=ProcessInfo.processInfo.environment["BRIDGE_TEST_ICON"].flatMap(MediaIcon.init(rawValue:)) ?? current.mediaIcon
            #else
            let icon=current.mediaIcon
            #endif
            view.arguments=[target.path,label,icon.rawValue]
            view.environment=viewEnv
            view.standardInput=FileHandle.nullDevice
            view.standardOutput=FileHandle.nullDevice
            view.standardError=FileHandle.standardError
            if placeFailure==nil && (try? view.run()) != nil {
                var saved:Published?
                let deadline=ProcessInfo.processInfo.systemUptime+30
                while view.isRunning {
                    if let source=Self.published(publicPath.path) {
                        saved=source
                        if job.isRunning {
                            connected=true
                            notify(publicPath,source)
                        }
                        break
                    }
                    if Self.cancelStartup(view,at:publicPath.path,deadline:deadline) {break}
                    if !job.isRunning && (try? Self.mountedAt(publicPath.path)) == nil {
                        if view.isRunning {view.terminate()}
                        break
                    }
                    Thread.sleep(forTimeInterval:0.12)
                }
                // Either child may exit first. An unplug tears down the private
                // backend even when FinderVolume is still waiting for requests.
                if view.isRunning && job.isRunning { childEnded.wait() }
                if !job.isRunning {
                    backendLost=true
                    closing(false)
                    if let saved=saved,view.isRunning {
                        let removed=retireOrphan(saved,privatePath:target.path,backend:job,view:view)
                        if !removed && view.isRunning {
                            throw Failure(.orphan)
                        }
                    }
                }
                view.waitUntilExit()
                viewStatus=view.terminationReason == .exit ? view.terminationStatus : 74
            }
            closing(false)
            // Release all NTFS references only after FSKit closed its handles.
            // No forced unmount. A busy private mount remains protected.
            var tries=0
            while job.isRunning {
                if (try? run("/sbin/umount",[target.path])) != nil {break}
                tries+=1
                if tries==5 && job.isRunning { closing(true) }
                Thread.sleep(forTimeInterval:tries<5 ? 0.25 : 2)
            }
        }
        job.waitUntilExit()
        let status=job.terminationReason == .exit ? job.terminationStatus : 50
        let sameDevice=matches()
        if backendLost || !sameDevice {
            if sameDevice { _=restoreReading() }
            throw Failure(.interrupted)
        }
        if !mounted || status != 0 || !connected || viewStatus != 0 {
            var detail:Failure
            if !mounted || status != 0 { detail=Self.diagnostic(status) }
            else if let failure=placeFailure {detail=failure}
            else if viewStatus==72 && usePlace {detail=Failure(.occupiedPath)}
            else if viewStatus==74 || connected {detail=Failure(.uncertain)}
            else {detail=Failure(.finderFailed)}
            detail.suffix = restoreReading() ? .restored : .checkUtility
            throw detail
        }
        if ejectCard() { return .ejected }
        guard restoreReading() else { throw Failure(.ejectUtility) }
        return .readOnly
    }
}

extension Disk {
    init(partition p:Partition) {
        self.init(id:p.id,token:String(p.token),bus:p.bus,name:"MountPoint "+p.id,mount:"",
                  size:Int64(p.size),free:-1,partition:p.uuid,physical:p.bus != "Disk Image",removable:p.removable,
                  partitionFamily:p.family,family:p.family,hasWriteAccess:p.writable)
    }
}
