// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import ServiceManagement

enum MountMode:String, Codable, CaseIterable {
    case manual, readOnly, readWrite
    var title:String {
        switch self {
        case .manual: return tr(.manualStart)
        case .readOnly: return tr(.readonly)
        case .readWrite: return tr(.writable)
        }
    }
}

// Preferences only. Neither UUIDs nor user defaults authorize access to a device.
struct VolumeRule:Codable, Equatable, Identifiable {
    let id:UUID
    let size:Int64
    let family:String
    let icon:MediaIcon
    let name:String
    var mode:MountMode
    // The old unattended profile was deliberately limited to the SD service.
    var serviceOnly=false
    var title:String { name.isEmpty ? (icon == .sd ? tr(.sd) : tr(.disk)) : name }
    var detail:String { "\(family)   \(amount(size))   \(id.uuidString.suffix(6))" }
    func matches(_ disk:Disk)->Bool {
        guard disk.ruleID==id, size==disk.size, family==disk.ruleFamily else {return false}
        #if BRIDGE_IMAGE_TEST
        return disk.bus=="Disk Image" && !disk.physical
        #else
        return disk.physical && (!serviceOnly || (disk.isSD && !disk.foreign && disk.partition==id))
        #endif
    }
}

extension Disk {
    // Partition hints remain stable after blkid identifies the filesystem in the guest.
    var ruleFamily:String { partitionFamily ?? (foreign ? (format.uppercased()=="ZFS" ? "ZFS" : "Linux") : "NTFS") }
    var ruleID:UUID? { partition ?? volumeUUID }
    var acceptsRules:Bool {
        #if BRIDGE_IMAGE_TEST
        return bus=="Disk Image" && !physical
        #else
        return physical && bus != "Disk Image"
        #endif
    }
    func canOverride(in disks:[Disk])->Bool {
        guard acceptsRules, let id=ruleID else {return false}
        return !disks.contains { $0.ruleID==id && $0.token != token }
    }
    func preference(_ mode:MountMode)->VolumeRule? {
        guard let id=ruleID, acceptsRules else {return nil}
        // Do not store temporary BSD names or mount paths in user preferences.
        let label=foreign ? "" : String(name.components(separatedBy:.controlCharacters).joined().prefix(64))
        return VolumeRule(id:id,size:size,family:ruleFamily,icon:mediaIcon,name:label,mode:mode)
    }
}

enum RuleScope: Codable,Equatable {
    case all
    case selected(String,UUID)
    case saved(UUID)
}
struct RuleChange:Codable,Equatable {
    let scope:RuleScope
    let mode:MountMode? // nil removes the exception and inherits the default
}

struct MountPolicy:Codable,Equatable {
    var standard:MountMode = .manual
    var exceptions:[VolumeRule] = []
    var enabled:Bool { standard != .manual || exceptions.contains { $0.mode != .manual } }
    func exception(for disk:Disk)->VolumeRule? { exceptions.first { $0.matches(disk) } }
    func mode(for disk:Disk,in disks:[Disk])->MountMode {
        guard disk.acceptsRules else {return .manual}
        if let id=disk.ruleID {
            guard disk.canOverride(in:disks) else {return .manual}
            if let rule=exceptions.first(where:{$0.id==id}) {
                // A stale or colliding identity must never inherit a wider default.
                return rule.matches(disk) ? rule.mode : .manual
            }
        }
        return standard
    }
    mutating func set(_ item:VolumeRule) {
        if let index=exceptions.firstIndex(where:{$0.id==item.id}) {exceptions[index]=item}
        else { exceptions.append(item) }
    }
    mutating func apply(_ change:RuleChange,device:Disk?,disks:[Disk])->Bool {
        switch change.scope {
        case .all:
            guard let mode=change.mode else {return false}
            standard=mode
        case .selected(let token,let id):
            guard let disk=device, disk.token==token, disk.ruleID==id, disk.canOverride(in:disks) else {return false}
            if let prior=exceptions.first(where:{$0.id==id}), !prior.matches(disk) {return false}
            if let mode=change.mode {
                guard var record=disk.preference(mode) else {return false}
                record.serviceOnly=exception(for:disk)?.serviceOnly ?? false
                set(record)
            } else {exceptions.removeAll{$0.id==id}}
        case .saved(let id):
            guard let i=exceptions.firstIndex(where:{$0.id==id}) else {return false}
            if let mode=change.mode {exceptions[i].mode=mode}
            else {exceptions.remove(at:i)}
        }
        return true
    }
}

// Keep the previous profile intact for rollback. Once saved, even an empty
// exceptions array takes precedence over the old SD-only preference.
struct MountRules {
    let prefs:UserDefaults
    let policy:MountPolicy
    static let key="VolumeMountPolicyV1"
    static let handledKey="HandledInsertionsV1"
    private static let bootID:String = {
        var size=0
        guard sysctlbyname("kern.bootsessionuuid",nil,&size,nil,0)==0,size>1 else {return UUID().uuidString}
        var buf=[CChar](repeating:0,count:size)
        guard sysctlbyname("kern.bootsessionuuid",&buf,&size,nil,0)==0 else {return UUID().uuidString}
        return String(cString:buf)
    }()
    private struct LegacySD:Codable {let partition:UUID;let size:Int64}
    static func load(_ prefs:UserDefaults = .standard)->MountRules {
        var policy=MountPolicy()
        if prefs.object(forKey:key) != nil {
            if let data=prefs.data(forKey:key),
               let saved=try? JSONDecoder().decode(MountPolicy.self,from:data),
               Set(saved.exceptions.map(\.id)).count==saved.exceptions.count {
                policy=saved
            }
        } else if let data=prefs.data(forKey:"AuthorizedSDv2"),
                  let old=try? JSONDecoder().decode(LegacySD.self,from:data), old.size>0 {
            policy.set(enrolled(old.partition,old.size,prefs.bool(forKey:"AutoRecordEnabled") ? .readWrite : .manual))
        }
        return MountRules(prefs:prefs,policy:policy)
    }
    static func enrolled(_ id:UUID,_ size:Int64,_ mode:MountMode)->VolumeRule {
        VolumeRule(id:id,size:size,family:"NTFS",icon:.sd,name:"",mode:mode,serviceOnly:true)
    }
    func updating(_ next:MountPolicy) throws -> MountRules {
        prefs.set(try JSONEncoder().encode(next),forKey:Self.key)
        let saved=Self.load(prefs)
        guard saved.policy==next else {throw Failure(.saveChoice)}
        return saved
    }
    func entry(_ d:Disk)->String { "\(Self.bootID)/\(d.token)/\(d.partition?.uuidString ?? "")" }
    private var handled:[String] {
        let list=prefs.stringArray(forKey:Self.handledKey) ?? [prefs.string(forKey:"HandledMediaEntryV2")].compactMap{$0}
        return list.filter{$0.hasPrefix(Self.bootID+"/")}
    }
    func mark(_ disk:Disk) {
        let stamp=entry(disk), list=handled
        if !list.contains(stamp) {prefs.set(list+[stamp],forKey:Self.handledKey)}
    }
    // Native NTFS is already read-only. Linux and ZFS need a guest even for reads.
    func eligible(_ disks:[Disk])->Disk? {
        guard policy.enabled else {return nil}
        let used=Set(handled)
        return disks.first { disk in
            guard !used.contains(entry(disk)) else {return false}
            switch policy.mode(for:disk,in:disks) {
            case .manual: return false
            case .readOnly: return disk.foreign
            case .readWrite: return disk.hasWriteAccess
            }
        }
    }
}

// The macOS login item is the source of truth. Reading it must never register
// the app, even when automatic card mounting is enabled.
struct Login {
    typealias Status = SMAppService.Status
    let read: () -> Status
    let register: () throws -> Void
    let unregister: () throws -> Void
    static let system = Login(read:{ SMAppService.mainApp.status },
                             register:{ try SMAppService.mainApp.register() },
                             unregister:{ try SMAppService.mainApp.unregister() })

    func set(_ on: Bool) throws {
        switch (on, read()) {
        // A fresh installation can report .notFound until first registration.
        case (true,.notRegistered), (true,.notFound): try register()
        case (false,.enabled), (false,.requiresApproval): try unregister()
        default: break
        }
    }
}
