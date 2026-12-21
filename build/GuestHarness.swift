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
        guard Bundle.main.bundleIdentifier=="local.mountpoint.guest-tests" else {throw ImageFailure("isolated app required")}
        _=NSApplication.shared
        let args=CommandLine.arguments
        let fixture=URL(fileURLWithPath:args[1]), expected=args[2]
        guard fixture.pathExtension=="img",try fixture.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true else {throw ImageFailure("fixture required")}
        let uuid=try guid(fixture.path)
        Disk.testPartition=uuid
        let suite="local.mountpoint.lab-"+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer {prefs.removePersistentDomain(forName:suite)}
        let store=try MountRules.load(prefs).updating(MountPolicy(standard:.readWrite))
        let s=Session(rule:store)
        s.listen()
        let name="MountPoint-"+UUID().uuidString
        let payload=Data(repeating:0x97,count:4097)
        for read in [false,true] {
            let raw=try run("/usr/bin/hdiutil",["attach","-nomount","-imagekey","diskimage-class=CRawDiskImage","-plist",fixture.path])
            let obj=try PropertyListSerialization.propertyList(from:raw,format:nil) as! [String:Any]
            let entities=obj["system-entities"] as! [[String:Any]]
            guard let node=entities.compactMap({$0["dev-entry"] as? String}).first(where:{$0.hasSuffix("s1")}) else {throw ImageFailure("no partition")}
            let id=URL(fileURLWithPath:node).lastPathComponent
            defer {
                if !s.busy,let p=Partition(id),p.bus=="Disk Image",p.uuid==uuid {
                    _=try? run("/usr/sbin/diskutil",["eject",id])
                }
            }
            guard let p=Partition(id),p.bus=="Disk Image",p.uuid==uuid,access("/dev/r"+id,R_OK|W_OK)==0 else {throw ImageFailure("unexpected fixture")}
            spin(35){s.destination != nil || !s.error.isEmpty}
            guard let d=s.session,let path=s.destination,d.partition==uuid,d.id==id,d.bus=="Disk Image",d.format==expected,
                  s.automatic,d.readOnly==read,Disk.published(path.path,readOnly:read) != nil else {
                throw ImageFailure("mount "+expected+" "+s.error+" visible="+String(s.disks.count))
            }
            let url=path.appendingPathComponent(name)
            do {
                if read {
                    let found=try Data(contentsOf:url)
                    try must(found==payload,"round trip")
                    do {try payload.write(to:path.appendingPathComponent(name+"-forbidden"),options:.withoutOverwriting)}
                    catch {print("PASS write refused",expected)}
                    try must(!FileManager.default.fileExists(atPath:path.appendingPathComponent(name+"-forbidden").path),"read-only write")
                } else {
                    try payload.write(to:url,options:.withoutOverwriting)
                    s.changePolicy(RuleChange(scope:.selected(d.token,uuid),mode:.readOnly))
                    try must(s.destination==path && s.policy.exception(for:d)?.mode == .readOnly,"live change")
                }
            } catch {s.stop();spin(35){!s.busy};throw error}
            s.stop()
            spin(35){!s.busy}
            try must(s.finished && s.ejected && s.error.isEmpty,"stop "+s.error)
            print("PASS",expected,read ? "read-only override" : "read-write default","automatic arrival, FSKit and eject")
            spin(0.7)
        }
    }
}
#endif
