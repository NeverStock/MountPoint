// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import IOKit

// A partition type is only a hint. The isolated backend verifies the actual
// filesystem with blkid before it even attempts to mount anything.
struct Partition {
    let id, bus, family:String
    let token, size:UInt64
    let uuid:UUID?
    let writable, removable:Bool
    static let types=[
        "0FC63DAF-8483-4772-8E79-3D69D8477DE4":"Linux",
        "0X83":"Linux", "LINUX":"Linux", "LINUX FILESYSTEM":"Linux",
        "6A898CC3-1DD2-11B2-99A6-080020736631":"ZFS",
        "516E7CBA-6ECF-11D6-8FF8-00022D09712B":"ZFS",
        "SOLARIS_USR":"ZFS", "FREEBSD_ZFS":"ZFS", "ZFS":"ZFS"
    ]
    static func property(_ device:io_service_t,_ key:String) -> String? {
        IORegistryEntryCreateCFProperty(device,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? String
    }
    static func family(_ device:io_service_t) -> String? {
        guard let value=property(device,"Content") else {return nil}
        return types[value.uppercased()]
    }
    static func list() -> [Partition] {
        var it:io_iterator_t=0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOMedia"),&it)==KERN_SUCCESS else {return []}
        defer {IOObjectRelease(it)}
        var parts=[Partition]()
        while true {
            let device=IOIteratorNext(it)
            if device==0 {break}
            defer {IOObjectRelease(device)}
            if family(device) != nil,let id=property(device,"BSD Name"),let part=Partition(id){parts.append(part)}
        }
        return parts.sorted{$0.id<$1.id}
    }
    init?(_ id:String) {
        guard id.utf8.count<24, id.range(of:#"^disk[0-9]+s[0-9]+\z"#,options:.regularExpression) != nil,
              let matching=IOBSDNameMatching(kIOMainPortDefault,0,id) else {return nil}
        let device=IOServiceGetMatchingService(kIOMainPortDefault,matching)
        guard device != 0 else {return nil}
        defer {IOObjectRelease(device)}
        var token:UInt64=0
        guard let family=Self.family(device), IORegistryEntryGetRegistryEntryID(device,&token)==KERN_SUCCESS, token>0 else {return nil}
        let proc=Process(),pipe=Pipe()
        proc.executableURL=URL(fileURLWithPath:"/usr/sbin/diskutil")
        proc.arguments=["info","-plist",id]
        proc.standardOutput=pipe;proc.standardError=FileHandle.nullDevice;proc.standardInput=FileHandle.nullDevice
        do {try proc.run()} catch {return nil}
        let raw=pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus==0,
            let d=try? PropertyListSerialization.propertyList(from:raw,format:nil) as? [String:Any],
            d["DeviceIdentifier"] as? String == id, d["DeviceNode"] as? String == "/dev/"+id,
            d["WholeDisk"] as? Bool==false, d["PartitionMapPartition"] as? Bool==true,
            d["OSInternalMedia"] as? Bool==false,
            let bus=d["BusProtocol"] as? String, !bus.isEmpty,
            d["Internal"] as? Bool==false || (bus=="Secure Digital" && d["RemovableMedia"] as? Bool==true),
            (d["MountPoint"] as? String ?? "").isEmpty,
            (d["FilesystemType"] as? String ?? "").isEmpty,
            let size=d["Size"] as? UInt64,size>=1024*1024,size<=Int64.max,
            IOObjectConformsTo(device,"IOMedia") != 0
        else {return nil}
        self.id=id;self.token=token;self.size=size;self.bus=bus;self.family=family
        uuid=(d["DiskUUID"] as? String).flatMap(UUID.init(uuidString:))
        writable=d["WritableMedia"] as? Bool==true
        removable=d["RemovableMedia"] as? Bool==true
    }
}

import DiskArbitration
// No timer or VM while waiting for a partition that macOS cannot mount.
final class PartitionEvents {
    private let hub:DASession
    private let changed:(String)->Void
    init?(_ changed:@escaping(String)->Void) {
        guard let hub=DASessionCreate(nil) else {return nil}
        self.hub=hub; self.changed=changed
        let context=Unmanaged.passUnretained(self).toOpaque()
        let notify:DADiskAppearedCallback={ disk,raw in
            guard let raw,let bsd=DADiskGetBSDName(disk) else {return}
            guard let desc=DADiskCopyDescription(disk) as? [String:Any],
                  let type=desc[kDADiskDescriptionMediaContentKey as String] as? String,
                  Partition.types[type.uppercased()] != nil else {return}
            Unmanaged<PartitionEvents>.fromOpaque(raw).takeUnretainedValue().changed(String(cString:bsd))
        }
        DARegisterDiskAppearedCallback(hub,nil,notify,context)
        DARegisterDiskDisappearedCallback(hub,nil,notify,context)
        DASessionSetDispatchQueue(hub,.main)
    }
    deinit {DASessionSetDispatchQueue(hub,nil)}
}
