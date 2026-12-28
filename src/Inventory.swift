// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import AppKit
import Virtualization
import IOKit

// Discovery is independent of the list of candidates for automatic mounting.
// No unknown disk, native filesystem or APFS container can become a driver input.
struct ExternalVolume:Codable,Equatable,Identifiable {
    let id:String, name:String, kind:String, path:String
    let size:Int64
    let status:Phrase
    var title:String {name.isEmpty ? (kind.isEmpty ? tr(.unknownFS):kind) : name}
}
struct ExternalDrive:Codable,Equatable,Identifiable {
    let id:String, token:String, bus:String, hardware:String
    let size:Int64
    let removable:Bool
    let volumes:[ExternalVolume]
    let restriction:Phrase?
    let layout:[String]
    let sector:Int
    var icon:MediaIcon {.select(bus:bus,removable:removable,hardware:hardware)}
    var title:String {icon == .sd ? tr(.sd) : hardware.isEmpty ? tr(.disk) : hardware}
    var isSlot:Bool {restriction == .slotUnavailable}
    var identity:String {isSlot ? "" : id+"  "+amount(size)}
    var confirmation:String {id+"-"+String(token.suffix(4))}
    var stamp:[String] {[id,token,bus,hardware,String(size),String(sector)]+layout}
    func contains(_ bsd:String)->Bool {id==bsd || volumes.contains{$0.id==bsd}}
}
enum VolumeFormat:String,CaseIterable,Codable {
    case exfat="ExFAT",fat="FAT32",mac="JHFS+",ntfs="NTFS",linux="ext4"
    var title:String {self == .mac ? "Mac OS Extended (Journaled)": self == .exfat ? "exFAT" : rawValue}
    var partitionType:String? {
        switch self {
        case .linux:return "0FC63DAF-8483-4772-8E79-3D69D8477DE4"
        case .ntfs:return "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"
        default:return nil
        }
    }
    var limit:Int {self == .fat ? 11 : self == .exfat ? 15 : 16}
    func accepts(_ label:String)->Bool {
        !label.isEmpty && label.utf8.count<=limit && label.first != "-" &&
        label.first != "_" && label.utf8.allSatisfy{(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==95}
    }
    func supported(_ drive:ExternalDrive)->Bool {
        guard drive.restriction==nil,!drive.isSlot,drive.size>0,[512,4096].contains(drive.sector) else {return false}
        if partitionType != nil && drive.sector != 512 {return false}
        if self == .linux && !VZVirtualMachine.isSupported {return false}
        if self == .fat && drive.size>2_000_000_000_000 {return false}
        return true
    }
}
enum Inventory {
    typealias Info=[String:Any]
    static func removable(_ d:Info)->Bool {
        d["RemovableMedia"] as? Bool ?? d["Removable"] as? Bool ?? false
    }
    // The built-in reader can detect an insertion without ever publishing IOMedia.
    // Its notice has no BSD node, storage, volume or authorization token.
    static let slotNotice=ExternalDrive(id:"sd-reader",token:"",bus:"Secure Digital",hardware:"",
        size:0,removable:true,volumes:[],restriction:.slotUnavailable,layout:[],sector:0)
    static func pendingCard(present:Bool?,configured:Bool?)->Bool {
        present == true && configured == false
    }
    static func cardInReader()->Bool? {
        let slot=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSDXCSlot"))
        guard slot != 0 else {return nil}
        defer {IOObjectRelease(slot)}
        func flag(_ key:String)->Bool? {
            IORegistryEntryCreateCFProperty(slot,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? Bool
        }
        return pendingCard(present:flag("Card Present"),configured:flag("Card Configured"))
    }
    static func display(_ disks:[ExternalDrive],pending:Bool)->[ExternalDrive] {
        if pending && !disks.contains(where:{$0.bus=="Secure Digital"}) {return disks+[slotNotice]}
        return disks
    }
    static func isExternal(_ d:Info)->Bool {
        #if FORMAT_LAB
        return d["WholeDisk"] as? Bool==true && d["BusProtocol"] as? String=="Disk Image" &&
            d["VirtualOrPhysical"] as? String=="Virtual" && d["DeviceIdentifier"] as? String==CommandLine.arguments.last
        #else
        guard d["WholeDisk"] as? Bool==true,d["VirtualOrPhysical"] as? String=="Physical",
              d["OSInternalMedia"] as? Bool != true,let bus=d["BusProtocol"] as? String, bus != "Disk Image" else {return false}
        return d["Internal"] as? Bool==false || (bus=="Secure Digital" && removable(d))
        #endif
    }
    static func clean(_ value:Any?)->String {
        String((value as? String ?? "").unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format }.prefix(128).map(String.init).joined())
    }
    static func rows(_ d:Info,_ key:String)->[Info] {d[key] as? [Info] ?? []}
    static func children(_ d:Info)->[Info] {rows(d,"Partitions")}
    static func volume(_ entry:Info, hardwareWritable:Bool)->ExternalVolume? {
        guard let id=entry["DeviceIdentifier"] as? String else {return nil}
        let info=try? Disk.describe(id)
        let d=info ?? entry
        let path=d["MountPoint"] as? String ?? ""
        let format=clean(d["FilesystemUserVisibleName"] ?? d["FilesystemType"])
        let hint=clean(entry["Content"])
        let kind=format.isEmpty ? (hint.hasSuffix("_scheme") ? "" : hint) : format
        let reason:Phrase
        if info==nil {reason = .listFailed}
        else if d["Locked"] as? Bool==true || d["APFSVolumeIsLocked"] as? Bool==true {reason = .encryptedDrive}
        else if !hardwareWritable || d["WritableMedia"] as? Bool==false {reason = .locked}
        else if !path.isEmpty {reason=d["WritableVolume"] as? Bool==true ? .writable : .readonly}
        else if hint=="EFI" || hint.contains("Recovery") || hint=="Apple_APFS" {reason = .protectedMedia}
        else if format.isEmpty {reason = .unknownFS}
        else if (d["VolumeSize"] as? Int64)==0 && d["VolumeUUID"]==nil {reason = .unconfirmedFS}
        else {reason = .osUnmounted}
        return ExternalVolume(id:id,name:clean(d["VolumeName"]),kind:kind,path:path,size:d["Size"] as? Int64 ?? 0,status:reason)
    }
    static func snapshot() throws -> [Info] {
        let data=try run("/usr/sbin/diskutil",["list","-plist"])
        guard let obj=try PropertyListSerialization.propertyList(from:data,format:nil) as? Info,
              let disks=obj["AllDisksAndPartitions"] as? [Info] else {throw Failure(.listFailed)}
        return disks
    }
    static func scan() throws ->[ExternalDrive] {
        let list=try snapshot()
        return list.compactMap { row in
            guard row["APFSPhysicalStores"]==nil,let id=row["DeviceIdentifier"] as? String,
                  id.range(of:"^disk[0-9]+$",options:.regularExpression) != nil,
                  let token=try? Disk.identify(id),let root=try? Disk.describe(id),isExternal(root) else {return nil}
            return describe(row,root,token,list)
        }
    }
    static func describe(_ row:Info,_ root:Info,_ token:String,_ list:[Info])->ExternalDrive? {
        guard let id=root["DeviceIdentifier"] as? String,let bus=root["BusProtocol"] as? String,
              let size=root["Size"] as? Int64,let sector=root["DeviceBlockSize"] as? Int else {return nil}
        let writable=root["WritableMedia"] as? Bool==true
        let parts=children(row)
        var entries=[Info](),layout=[String]()
        var protected=root["OSInternalMedia"] as? Bool != false || root["RAIDMaster"] as? Bool==true ||
            root["RAIDSlice"] as? Bool==true || root["SystemImage"] as? Bool==true ||
            root["Bootable"] as? Bool==true || size<268435456 || ![512,4096].contains(sector)
        for part in parts {
            guard let child=part["DeviceIdentifier"] as? String,child.hasPrefix(id+"s") else {protected=true;continue}
            let content=clean(part["Content"])
            let uid=clean(part["DiskUUID"])
            let entry=(try? Disk.identify(child)) ?? ""
            layout.append([child,entry,uid,content,String(part["Size"] as? Int64 ?? 0)].joined(separator:"/"))
            if entry.isEmpty || content.contains("RAID") || content.hasPrefix("Apple_APFS") ||
                content.contains("Recovery") || content.contains("CoreStorage") {protected=true}
            if content=="EFI" {continue}
            let containers=list.filter {rows($0,"APFSPhysicalStores").contains{$0["DeviceIdentifier"] as? String==child}}
            let logical=containers.flatMap{rows($0,"APFSVolumes")}
            if !containers.isEmpty {protected=true}
            entries += logical.isEmpty ? [part] : logical
        }
        if entries.isEmpty {entries=[row];if !parts.isEmpty {protected=true}}
        let volumes=entries.compactMap{volume($0,hardwareWritable:writable)}
        if volumes.count != 1 || volumes.contains(where:{$0.path=="/" || $0.path.hasPrefix("/System/") ||
            $0.status == .listFailed || $0.status == .encryptedDrive || $0.status == .protectedMedia}) {protected=true}
        guard (try? Disk.identify(id))==token else {return nil}
        return ExternalDrive(id:id,token:token,bus:bus,hardware:clean(root["MediaName"]),size:size,
            removable:removable(root),volumes:volumes,
            restriction:!writable ? .locked : protected ? .protectedMedia:nil,layout:layout,sector:sector)
    }
}

struct FormatRequest:Codable {
    let token:String, proof:String, name:String
    let format:VolumeFormat
    func valid(for disk:ExternalDrive)->Bool {
        token==disk.token && proof==disk.confirmation && format.accepts(name) && format.supported(disk)
    }
}
#if !BRIDGE_PANEL
enum DiskFormat {
    static let helper=engine.deletingLastPathComponent().appendingPathComponent("FormatVolume")
    static func protectStartup(_ disk:ExternalDrive) throws {
        let data=try run("/usr/sbin/diskutil",["info","-plist","/"])
        guard let root=try PropertyListSerialization.propertyList(from:data,format:nil) as? Inventory.Info,
              let stores=root["APFSPhysicalStores"] as? [Inventory.Info],!stores.isEmpty,
              stores.allSatisfy({store in
                  guard let part=store["APFSPhysicalStore"] as? String,let physical=try? Disk.describe(part),
                        let parent=physical["ParentWholeDisk"] as? String else {return false}
                  return parent != disk.id
              }) else {throw Failure(.protectedMedia)}
    }
    static func perform(_ request:FormatRequest,on disk:ExternalDrive) throws {
        guard request.valid(for:disk),getuid() != 0, disk.id.range(of:"^disk[0-9]+$",options:.regularExpression) != nil
            else {throw Failure(.verify)}
        try protectStartup(disk)
        let format=request.format
        if format.partitionType != nil {
            guard FileManager.default.isExecutableFile(atPath:helper.path) else {throw Failure(.setupNeedsInstall)}
        }
        func sameDrive()throws {
            guard try Disk.identify(disk.id)==disk.token,
                  let current=try Inventory.scan().first(where:{$0.token==disk.token}),
                  current.stamp==disk.stamp,request.valid(for:current),
                  try Disk.identify(disk.id)==disk.token else {throw Failure(.changed)}
        }
        try sameDrive()
        // Never force a busy disk, never pass a name as an executable or shell command.
        if disk.volumes.contains(where:{!$0.path.isEmpty}) {
            do {_=try run("/usr/sbin/diskutil",["unmountDisk",disk.id])}catch{throw Failure(.busy)}
            try sameDrive()
        }
        let arguments = format.partitionType.map {["%"+$0+"%","%noformat%"]} ?? [format.rawValue,request.name]
        do {
            _=try run("/usr/sbin/diskutil",["partitionDisk","-noEFI",disk.id,"GPT"]+arguments+["0"])
            guard try Disk.identify(disk.id)==disk.token else {throw Failure(.changed)}
            let child=disk.id+"s1"
            let identity=try Disk.identify(child)
            let p=try Disk.describe(child)
            guard p["ParentWholeDisk"] as? String==disk.id,p["WholeDisk"] as? Bool==false,
                  p["WritableMedia"] as? Bool==true,let uuid=p["DiskUUID"] as? String,UUID(uuidString:uuid) != nil,
                  let length=p["Size"] as? Int64, length>disk.size/2,length<=disk.size,
                  let offset=p["PartitionMapPartitionOffset"] as? Int64,offset>0,offset<=disk.size-length,
                  try Disk.identify(child)==identity, try Disk.identify(disk.id)==disk.token else {throw Failure(.changed)}
            if format.partitionType==nil {
                let fs=(p["FilesystemType"] as? String)?.lowercased()
                guard fs == (format == .mac ? "hfs":format == .fat ? "msdos":"exfat") else {throw Failure(.formatFailed)}
                return
            }
            guard p["Content"] as? String == (format == .linux ? "Linux Filesystem":"Microsoft Basic Data"),
                  p["DeviceBlockSize"] as? Int==512, (p["MountPoint"] as? String ?? "").isEmpty else {throw Failure(.formatFailed)}
            let proc=Process(),input=Pipe()
            proc.executableURL=helper
            proc.arguments=[format.rawValue,child,identity,String(length),String(offset),request.name]
            proc.standardInput=input
            proc.standardOutput=FileHandle.nullDevice;proc.standardError=FileHandle.nullDevice
            try input.fileHandleForWriting.write(contentsOf:Data(("FORMAT "+identity+"\n").utf8))
            try input.fileHandleForWriting.close()
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus==0 else {throw Failure(.formatFailed)}
            guard try Disk.identify(disk.id)==disk.token,try Disk.identify(child)==identity else {throw Failure(.changed)}
        } catch {
            // Even cancelling the system prompt at this stage can leave a new GPT.
            throw Failure(.formatFailed)
        }
    }
}
#endif
