// Test build only. Requires BRIDGE_IMAGE_TEST; will never authorize a physical device.
#if BRIDGE_IMAGE_TEST
import AppKit
import Foundation

struct ImageFailure: LocalizedError {
    let errorDescription: String?
    init(_ text:String) { errorDescription=text }
}
@main struct InsertTest {
    static func must(_ predicate:@autoclosure () -> Bool, _ message:String) throws {
        if !predicate() { throw ImageFailure(message) }
    }
    static func spin(_ seconds:Double,until:@escaping ()->Bool = {false}) {
        let end=Date().addingTimeInterval(seconds)
        while !until() && Date() < end {
            _=RunLoop.main.run(mode:.default,before:Date().addingTimeInterval(0.05))
        }
    }
    static func attach(_ path:String) throws -> String {
        let raw=try run("/usr/bin/hdiutil",["attach","-imagekey","diskimage-class=CRawDiskImage","-plist",path])
        let plist=try PropertyListSerialization.propertyList(from:raw,format:nil) as! [String:Any]
        let items=plist["system-entities"] as! [[String:Any]]
        let dev=items.first(where:{$0["mount-point"] != nil})!["dev-entry"] as! String
        return URL(fileURLWithPath:dev).lastPathComponent
    }
    static func eject(_ id:String, _ uuid:UUID) throws {
        let m=try Disk.describe(id)
        guard m["BusProtocol"] as? String=="Disk Image", m["DiskUUID"] as? String == uuid.uuidString else { throw ImageFailure("Unexpected media") }
        _=try run("/usr/sbin/diskutil",["eject",id])
    }
    static func guid(_ path:String) throws -> UUID {
        let fh=try FileHandle(forReadingFrom:URL(fileURLWithPath:path))
        defer { try? fh.close() }
        try fh.seek(toOffset:1040)
        let raw=fh.readData(ofLength:16)
        let b=[3,2,1,0,5,4,7,6,8,9,10,11,12,13,14,15].map { raw[$0] }
        return UUID(uuid:(b[0],b[1],b[2],b[3],b[4],b[5],b[6],b[7],b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15]))
    }
    @MainActor static func main() {
        do {try exercise()} catch {print("FAIL",error.localizedDescription);exit(1)}
    }
    @MainActor static func exercise() throws {
        _=NSApplication.shared
        let f=CommandLine.arguments
        let uuid=try guid(f[1])
        let suite="local.mountpoint.lab-"+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        Disk.testPartition=uuid
        let useDefault=f[1].hasSuffix("trial2.img")
        var policy=MountPolicy()
        if useDefault {policy.standard = .readWrite}
        else {policy.set(VolumeRule(id:uuid,size:83886080,family:"NTFS",icon:.image,name:"MPTrial",mode:.readWrite))}
        _=try MountRules.load(prefs).updating(policy)
        guard Bundle.main.bundleIdentifier == "local.mountpoint.image-tests" else { throw ImageFailure("Expected isolated test bundle") }
        let s=Session(rule:MountRules.load(prefs))
        let previous=s.language
        defer { s.language=previous }
        s.listen()
        spin(1)

        let begin=ProcessInfo.processInfo.systemUptime
        let id=try attach(f[1])
        spin(30){ s.destination != nil || !s.error.isEmpty }
        guard let path=s.destination,let active=s.session,active.id==id,active.partition==uuid,!active.physical,active.bus=="Disk Image",s.automatic,Disk.published(path.path) != nil else {throw ImageFailure("Not a lab disk: "+s.error)}
        func uptime()->Double {ProcessInfo.processInfo.systemUptime}
        func note(_ name:String){
          print("STAGE",name,uptime()-begin);fflush(stdout)
          if CommandLine.arguments.count>2 && CommandLine.arguments[2]=="bench" && ["idle","work","wrote32","read32","small60","settled"].contains(name) {
              _=readLine()
          }
        }
        note("connected")
        print("PUBLIC",path.path);fflush(stdout)
        let mode=f.count>2 ? f[2]:"bench"
        let manual=mode=="finder"
        let bytes=Data((0..<(2*1024*1024)).map{UInt8(truncatingIfNeeded: $0 &* 29)})
        let marker=path.appendingPathComponent("data.bin")
        let files=path.appendingPathComponent("bench")
        RunLoop.main.run(until:Date().addingTimeInterval(mode=="bench" ? 3:0.5))
        note("idle")
        RunLoop.main.run(until:Date().addingTimeInterval(mode=="bench" ? 25:0.1))
        note("work")
        do {
          let writeStart=uptime()
          try FileManager.default.createDirectory(at:files,withIntermediateDirectories:false)
          try Data().write(to:marker,options:.withoutOverwriting)
          let h=try FileHandle(forWritingTo:marker)
          for _ in 1...16 {try h.write(contentsOf:bytes)}
          try h.synchronize(); try h.close()
          print("WRITE_SECONDS",uptime()-writeStart)
          note("wrote32")
          let rd=try FileHandle(forReadingFrom:marker)
          for _ in 1...16 {
             let data=rd.readData(ofLength:bytes.count)
             try must(data==bytes,"readback")
          }
          try rd.close()
          note("read32")
          for i in 1...60 {
             let a=files.appendingPathComponent("file-\(i)")
             let b=files.appendingPathComponent("entry-\(i)")
             try bytes.prefix(4096).write(to:a,options:.withoutOverwriting)
             try FileManager.default.moveItem(at:a,to:b)
             try FileManager.default.removeItem(at:b)
          }
          try FileManager.default.removeItem(at:files)
          note("small60")
        } catch {
           print("work error",error)
           s.stop();spin(35){!s.busy}
           throw error
        }
        RunLoop.main.run(until:Date().addingTimeInterval(mode=="bench" ? 3:0.2));note("settled")
        if manual {
            print("FINDER_READY",path.path);fflush(stdout)
            spin(360){!s.busy}
            if s.busy {s.stop();spin(30){!s.busy};throw ImageFailure("Finder timeout")}
        }else{s.stop()}
        spin(35){!s.busy}
        try must(s.finished && s.ejected && s.error.isEmpty, "stop "+s.error)
        note("clean_eject")
        s.changePolicy(RuleChange(scope:useDefault ? .all : .saved(uuid),mode:.manual))
        try must(!MountRules.load(prefs).policy.enabled,"could not disable automatic mount")
        let check=try attach(f[1])
        let disk=try Disk.from(check)
        print("NATIVE",disk.mount)
        try must(disk.partition==uuid && !disk.physical,"wrong volume")
        spin(1.2)
        try must(!s.busy && s.rule.eligible([disk])==nil,"manual mode unexpectedly mounted")
        let d=try Data(contentsOf:URL(fileURLWithPath:disk.mount).appendingPathComponent("data.bin"))
        try must(d.count==bytes.count*16,"size")
        for i in 0..<16 {try must(d[(i*bytes.count)..<((i+1)*bytes.count)]==bytes,"native readback")}
        try must(!FileManager.default.fileExists(atPath:disk.mount+"/bench"),"directory still present")
        try eject(check,uuid)
        note("PASS-native")
    }
}
#endif
