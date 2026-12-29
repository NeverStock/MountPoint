// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Virtualization

extension Disk {
    // This is only an affordance. Recheck the actual media, layout, NTFS and
    // journal in the controller and helper before any operation.
    var canCheckJournal:Bool {
        !foreign && physical && hasWriteAccess && bus != "Disk Image" &&
        partition != nil && volumeUUID != nil && mount.hasPrefix("/Volumes/") &&
        id.range(of:"^disk[0-9]+s[0-9]+$",options:.regularExpression) != nil &&
        size>=67108864 && size%512==0 && VZVirtualMachine.isSupported
    }
}

#if !BRIDGE_PANEL
struct JournalTicket {
    let disk:Disk,root:ExternalDrive,offset:Int64,signature:UInt64
    let created=ProcessInfo.processInfo.systemUptime
    func valid(_ current:Disk)->Bool {
        let age=ProcessInfo.processInfo.systemUptime-created
        return age>=0 && age<600 && current.token==disk.token && current.id==disk.id &&
            current.size==disk.size && current.partition==disk.partition &&
            current.volumeUUID==disk.volumeUUID && current.mount==disk.mount &&
            current.canCheckJournal && signature != 0
    }
}

enum NTFSJournal {
    private static let helper=engine.deletingLastPathComponent().appendingPathComponent("JournalVolume")

    // A Microsoft Reserved partition alongside NTFS is normal on a Windows GPT.
    // Only hand off the selected data partition. Never operate on a whole disk.
    private static func inspect(_ disk:Disk,unmounted:Bool=false) throws -> (ExternalDrive,Int64) {
        guard getuid() != 0,disk.canCheckJournal,disk.matches() else {throw Failure(.changed)}
        let p=try Disk.describe(disk.id)
        guard let parent=p["ParentWholeDisk"] as? String,disk.id.hasPrefix(parent+"s"),
              let root=try Inventory.scan().first(where:{$0.id==parent}),
              root.sector==512,root.bus==disk.bus,root.volumes.contains(where:{$0.id==disk.id}),
              p["WholeDisk"] as? Bool==false,p["WritableMedia"] as? Bool==true,
              p["Content"] as? String=="Microsoft Basic Data",
              p["DeviceBlockSize"] as? Int==512,p["Size"] as? Int64==disk.size,
              let uuid=p["DiskUUID"] as? String,UUID(uuidString:uuid)==disk.partition,
              let offset=p["PartitionMapPartitionOffset"] as? Int64,offset>0,offset%512==0,
              root.size>=disk.size,offset<=root.size-disk.size else {throw Failure(.journalUnsafe)}
        let whole=try Disk.describe(parent)
        guard Inventory.isExternal(whole),whole["OSInternalMedia"] as? Bool==false,
              whole["Content"] as? String=="GUID_partition_scheme",
              whole["WritableMedia"] as? Bool==true,whole["Bootable"] as? Bool != true,
              [whole,p].allSatisfy({ item in
                  !["RAIDMaster","RAIDSlice","SystemImage","Locked","Encrypted","APFSVolumeIsLocked"].contains {
                      item[$0] as? Bool==true
                  }
              }) else {throw Failure(.journalUnsafe)}
        try DiskFormat.protectStartup(root)
        if unmounted {
            guard (p["MountPoint"] as? String ?? "").isEmpty else {throw Failure(.journalOpen)}
        } else {
            let fresh=try Disk.from(disk.id)
            guard fresh.token==disk.token,fresh.mount==disk.mount,fresh.volumeUUID==disk.volumeUUID,
                  fresh.partition==disk.partition,fresh.size==disk.size,fresh.canCheckJournal,
                  root.volumes.first(where:{$0.id==disk.id})?.status == .readonly else {throw Failure(.changed)}
        }
        guard disk.matches(),try Disk.identify(parent)==root.token else {throw Failure(.changed)}
        return (root,offset)
    }

    private static func invoke(_ disk:Disk,signature:UInt64=0) throws -> UInt64 {
        let proc=Process(),input=Pipe(),output=Pipe()
        proc.executableURL=helper
        proc.arguments=[disk.id,disk.token,String(disk.size),String(signature)]
        proc.standardInput=input
        proc.standardOutput=output
        proc.standardError=FileHandle.nullDevice
        guard disk.matches() else {throw Failure(.changed)}
        do {try proc.run()} catch {throw Failure(.setupNeedsInstall)}
        let command=(signature==0 ? "PREVIEW ":"RECOVER ")+disk.token+"\n"
        try? input.fileHandleForWriting.write(contentsOf:Data(command.utf8))
        input.fileHandleForWriting.closeFile()
        let result=output.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationReason == .exit else {throw Failure(signature==0 ? .journalUnsafe:.journalFailed)}
        switch proc.terminationStatus {
        case 0:
            if signature != 0 {return 0}
            guard let value=UInt64(String(decoding:result,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)),
                  value != 0 else {throw Failure(.journalUnsafe)}
            return value
        case 10 where signature==0:return 0
        case 19:throw Failure(.journalOpen)
        case 65:throw Failure(.journalUnsafe)
        default:throw Failure(signature==0 ? .journalUnsafe:.journalFailed)
        }
    }

    static func preview(_ disk:Disk) throws -> JournalTicket? {
        let (root,offset)=try inspect(disk)
        let signature=try invoke(disk)
        let (after,start)=try inspect(disk)
        guard root.stamp==after.stamp,offset==start else {throw Failure(.changed)}
        return signature==0 ? nil:JournalTicket(disk:disk,root:root,offset:offset,signature:signature)
    }

    static func recover(_ ticket:JournalTicket) throws {
        let disk=ticket.disk
        func recheck(_ unmounted:Bool) throws {
            let (root,offset)=try inspect(disk,unmounted:unmounted)
            guard ticket.valid(disk),root.stamp==ticket.root.stamp,offset==ticket.offset else {throw Failure(.changed)}
        }
        try recheck(false)
        guard let lock=NativeMountGuard(id:disk.id,token:disk.token),disk.matches() else {throw Failure(.changed)}
        let outcome:Result<Void,Error>=Result {
            // No force. Respect open files and leave the original mount alone on refusal.
            guard (try? run("/usr/sbin/diskutil",["unmount",disk.id])) != nil else {throw Failure(.journalOpen)}
            try recheck(true)
            _=try invoke(disk,signature:ticket.signature)
        }
        lock.end()
        guard disk.restore(),let restored=try? Disk.from(disk.id),restored.token==disk.token,
              restored.volumeUUID==disk.volumeUUID, restored.partition==disk.partition else {
            var failure=Failure(.journalRestore)
            if case .failure(let error)=outcome {failure=Failure.from(error);failure.suffix = .journalRestore}
            throw failure
        }
        try outcome.get()
    }
}
#endif
