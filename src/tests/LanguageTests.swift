// SPDX-License-Identifier: GPL-2.0-or-later
#if BRIDGE_UI_TEST
import SwiftUI
import AppKit
import ServiceManagement

// Build under a distinct bundle identifier. No disk scan, login change, or mount.
@main @MainActor
struct LanguageTests {
    static let directory = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    static func check(_ condition: @autoclosure ()->Bool, _ reason: String) {
        if !condition() {
            fputs("FAIL "+reason+"\n",stderr)
            exit(1)
        }
    }
    static func table(_ lang:Language,_ file:String) throws -> [String:String] {
        let url = Bundle.main.resourceURL!.appendingPathComponent(lang.rawValue+".lproj/"+file+".strings")
        return try PropertyListSerialization.propertyList(from:try Data(contentsOf:url),format:nil) as! [String:String]
    }
    static func checkStrings(_ lang:Language) throws {
        let dict = try table(lang,"Localizable")
        check(Set(dict.keys)==Set(Phrase.allCases.map(\.rawValue)),lang.rawValue+" missing or unknown key")
        let info = try table(lang,"InfoPlist")
        check(Set(info.keys)==["NSNetworkVolumesUsageDescription","NSRemovableVolumesUsageDescription"],"usage keys")
        let types: [Phrase:Int] = [.updateAvailable:1,.used:1,.free:1,.capacity:2,.path:1,.sidebarPath:1,.enableTitle:1,.commandFailed:1,.sessionFailed:1,.conflict:1,.systemError:1]
        for (k,v) in dict.merging(info,uniquingKeysWith:{a,_ in a}) {
            check(!v.isEmpty && v==v.trimmingCharacters(in:.whitespacesAndNewlines),"empty or padded "+k)
            check(!v.contains("·") && !v.contains("•") && !v.contains("�"),"punctuation "+k)
            if lang != .ru && lang != .uk {check(v.range(of:"[А-Яа-яЁё]",options:.regularExpression)==nil,"Cyrillic "+k)}
            guard let phrase=Phrase(rawValue:k) else {continue}
            check(lang.text(phrase)==v,"wrong bundle "+k)
            let count=types[phrase] ?? 0
            var scrubbed=v
            for i in 0..<count {
                let marker="%"+String(i+1)+"$@"
                check(scrubbed.components(separatedBy:marker).count==2,"placeholder "+k)
                scrubbed=scrubbed.replacingOccurrences(of:marker,with:"")
            }
            check(!scrubbed.contains("%"),"extra placeholder "+k)
            let args=(0..<count).map {"A\($0) %1$@ 💽 % Пример"}
            for arg in args { check(lang.text(phrase,args).contains(arg),"interpolation "+k) }
        }
        for (key,embedded) in [(Phrase.help1,Phrase.thisVolume),(.exceptionHint,.inheritMode),(.preparing,.writable),(.help3,.safe),(.ejectHint,.safe),(.fullAccess,.manualButton)] {
            check(tr(key).contains(tr(embedded)),key.rawValue+" disagrees with "+embedded.rawValue)
        }
        let sep=Locale(identifier:lang.rawValue).decimalSeparator!
        check(amount(125_100_000_000)=="125"+sep+"1\u{a0}"+tr(.gb),"unit "+amount(125_100_000_000))
        check(Disk.diagnostic(906).text.contains("906"),"error code")
        check(Disk.diagnostic(54).text==tr(.fullAccess),"service error")
        print("PASS",lang.rawValue,dict.count,"messages and",info.count,"usage strings",amount(125_100_000_000))
    }
    static func snapshot<V:View>(_ content:V,_ name:String,_ dark:Bool=false) throws {
        let host=NSHostingView(rootView:content)
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:580,height:500),styleMask:[.borderless],backing:.buffered,defer:false)
        window.appearance=NSAppearance(named:dark ? .darkAqua : .aqua)
        window.isReleasedWhenClosed=false
        window.contentView=host
        let size=host.fittingSize
        check(size.width>120 && size.width<=581 && size.height>25 && size.height<=725,"unexpected size \(name) \(size)")
        window.setContentSize(size)
        host.layoutSubtreeIfNeeded()
        if ProcessInfo.processInfo.environment["MP_JOURNAL_PREVIEWS"]=="1" &&
            !name.contains("-journal") {window.close();return}
        if ProcessInfo.processInfo.environment["MP_MEDIA_PREVIEWS"]=="1" &&
            !["-format","-native","-media","-reader"].contains(where:name.hasSuffix) {window.close();return}
        let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
        host.cacheDisplay(in:host.bounds,to:bitmap)
        let output=bitmap.representation(using:.png,properties:[:])!
        try output.write(to:directory.appendingPathComponent(name+".png"))
        print(name,Int(size.width),Int(size.height))
        window.close()
    }
    static func checkWindow(_ model: Session, _ language: Language) {
        let window=BridgeWindow(model:model)
        defer {window.close()}
        check(window.title=="MountPoint" && window.styleMask.contains(.closable),"native title bar")
        let items=window.toolbar!.items.filter{$0.itemIdentifier != .flexibleSpace}
        check(items.map(\.label) == [tr(.refresh),tr(.language),tr(.how)],"toolbar labels")
        check(items.allSatisfy{$0.label == $0.toolTip && $0.image != nil},"toolbar icons")
        check(items[0].isEnabled,"free space refresh")
        let globe=items[1] as! NSMenuToolbarItem
        let options=globe.menu.items.filter{!$0.isSeparatorItem}
        check(options.map(\.title)==Language.allCases.map(\.name),"available languages")
        check(options.filter{$0.state == .on}.map(\.title)==[language.name],"checked language")
        let original=model.session?.label
        let next:Language=language == .en ? .fr : .en
        for choice in [next, language] {
            let menu=globe.menu
            let index=menu.items.firstIndex{($0.representedObject as? String)==choice.rawValue}!
            menu.performActionForItem(at:index)
            window.updateToolbar()
            check(model.language==choice && Language.current==choice,"toolbar language action")
            check(globe.label==tr(.language) && items[2].toolTip==tr(.how),"toolbar translation")
            check(globe.menu.items.filter{$0.state == .on}.map(\.title)==[choice.name],"updated selection")
        }
        // The user's live volume name is frozen at mount time.
        check(original==model.session?.label,"stable session label")
        model.closing=true
        window.updateToolbar()
        check(!items[0].isEnabled,"block refresh during eject")
        func shortcut(_ key:String,_ mods:NSEvent.ModifierFlags)->Bool {
            let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:mods,timestamp:0,
                windowNumber:window.windowNumber,context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:0)!
            return window.performKeyEquivalent(with:event)
        }
        check(shortcut("r",.command) && model.closing,"refresh shortcut while disabled")
        model.closing=false
        window.updateToolbar()
        check(items[0].isEnabled,"restore refresh after eject")
        check(shortcut("?",[.command,.shift]) && model.help,"help shortcut")
        model.help=false
        let size=window.contentView!.fittingSize
        check(window.contentLayoutRect.width == Dashboard.width && size.height==window.contentLayoutRect.height,"toolbar layout")
        check(shortcut("w",.command),"close shortcut")
        print("PASS",language.rawValue,"AppKit toolbar, keyboard and window layout")
    }
    static func testRules(_ disk:Disk,_ other:Disk,_ login:Login) throws {
        let suite="local.mountpoint.rules-test-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        let uuid=disk.partition!
        let empty=MountRules.load(defaults)
        check(empty.policy.standard == .manual && !empty.policy.enabled && empty.eligible([disk,other])==nil,"fresh install")
        let old=try JSONSerialization.data(withJSONObject:["partition":uuid.uuidString,"size":disk.size])
        defaults.set(old,forKey:"AuthorizedSDv2")
        let disabled=MountRules.load(defaults)
        check(!disabled.policy.enabled && disabled.policy.exception(for:disk)?.mode == .manual,"old disabled rule")
        defaults.set(true,forKey:"AutoRecordEnabled")
        let initial=MountRules.load(defaults)
        let denied=Session(rule:initial,login:login)
        denied.disks=[disk];denied.selected=disk.id
        denied.start(disk,automatic:true)
        check(!denied.busy && denied.issue?.key == .notApproved && denied.rule.eligible([disk])==nil,"no automatic password fallback")
        defaults.removeObject(forKey:MountRules.handledKey)
        check(initial.policy.exception(for:disk)?.serviceOnly == true && initial.policy.exceptions.count==1,"migration")
        check(initial.eligible([other,disk])==disk && initial.eligible([other])==nil,"old profile leaked to USB")
        defaults.set(initial.entry(disk),forKey:"HandledMediaEntryV2")
        check(initial.eligible([disk])==nil,"legacy ejection marker")
        defaults.removeObject(forKey:"HandledMediaEntryV2")
        let session=Session(rule:initial,login:login)
        session.disks=[disk,other];session.selected=other.id
        let selected=RuleScope.selected(other.token,other.partition!)
        session.changePolicy(RuleChange(scope:.selected("stale",other.partition!),mode:.readWrite))
        check(session.policy==initial.policy,"device replaced while editing")
        session.changePolicy(RuleChange(scope:selected,mode:.manual))
        session.changePolicy(RuleChange(scope:.all,mode:.readWrite))
        check(session.rule.eligible([other])==nil && session.rule.eligible([disk])==disk,"manual exception")
        session.changePolicy(RuleChange(scope:selected,mode:.readWrite))
        check(session.rule.eligible([other])==nil,"setting caused live remount")
        func testDisk(_ id:UUID?,_ token:String,_ format:String?=nil,_ writable:Bool=true,_ bus:String="USB")->Disk {
            Disk(id:token == "z" ? "disk9s2" : other.id,token:token,bus:bus,name:"Lab",mount:"",size:disk.size,free:-1,partition:id,physical:bus != "Disk Image",removable:false,family:format,hasWriteAccess:writable)
        }
        let reconnected=testDisk(other.partition,"new")
        check(session.rule.eligible([reconnected])==reconnected,"new insertion ignored")
        session.rule.mark(disk)
        session.rule.mark(reconnected)
        check(MountRules.load(defaults).eligible([reconnected,disk])==nil,"second device cleared first marker")
        let clone=testDisk(other.partition,"clone")
        check(session.rule.eligible([clone,reconnected])==nil,"duplicate identity")
        check(session.rule.eligible([testDisk(uuid,"copy")])==nil,"old SD rule used on a different bus")
        check(session.rule.eligible([testDisk(UUID(),"vd",nil,true,"Disk Image")])==nil,"unexpected image")
        check(session.rule.eligible([testDisk(UUID(),"locked","Linux",false)])==nil,"write to locked media")
        session.changePolicy(RuleChange(scope:.saved(other.partition!),mode:nil))
        session.changePolicy(RuleChange(scope:.saved(uuid),mode:nil))
        session.changePolicy(RuleChange(scope:.all,mode:.readOnly))
        check(MountRules.load(defaults).policy.exceptions.isEmpty,"removed rule came back")
        check(session.rule.eligible([clone])==nil,"read-only NTFS should stay native")
        for kind in ["Linux","ext2","ext3","ext4","Btrfs","XFS","ZFS"] {
            let foreign=testDisk(UUID(),"foreign-"+kind,kind,false)
            check(session.rule.eligible([foreign])==foreign,"read-only guest "+kind)
            session.disks=[foreign];session.selected=foreign.id
            session.changePolicy(RuleChange(scope:.selected(foreign.token,foreign.partition!),mode:.manual))
            check(session.rule.eligible([foreign])==nil,"per-volume manual "+kind)
            let fresh=testDisk(foreign.partition,foreign.token+"-new",foreign.ruleFamily)
            check(MountRules.load(defaults).policy.exception(for:fresh)?.mode == .manual,"recognise guest after probe "+kind)
        }
        let lockedNTFS=testDisk(UUID(),"protected",nil,false)
        session.disks=[lockedNTFS];session.selected=lockedNTFS.id
        session.start(lockedNTFS)
        check(!session.busy,"write-protected NTFS")
        let zfs=testDisk(UUID(),"z","ZFS")
        let linux=testDisk(UUID(),"linux","Linux")
        session.disks=[linux,zfs];session.selected=zfs.id
        session.changePolicy(RuleChange(scope:.selected(zfs.token,zfs.partition!),mode:.readWrite))
        check(session.policy.mode(for:zfs,in:session.disks) == .readWrite && session.policy.mode(for:linux,in:session.disks) == .readOnly,"mode override")
        session.changePolicy(RuleChange(scope:.selected(zfs.token,zfs.partition!),mode:nil))
        check(session.policy.mode(for:zfs,in:session.disks) == .readOnly,"return to default")
        let unidentified=testDisk(nil,"legacy","Linux")
        check(!unidentified.canOverride(in:[unidentified]) && session.policy.mode(for:unidentified,in:[unidentified]) == .readOnly,"missing identifier")
        let snapshot=PanelState(session)
        let serialized=try JSONEncoder().encode(snapshot)
        let received=try JSONDecoder().decode(PanelState.self,from:serialized)
        check(received.policy==session.policy && received.selected==session.selected,"policy window sync")
        defaults.set(Data("invalid".utf8),forKey:MountRules.key)
        check(!MountRules.load(defaults).policy.enabled,"corrupt store resurrected SD")
        print("PASS defaults, migration, guest modes, overrides, rollback, duplicate IDs, stale actions, eject markers and panel sync")
    }
    static func testBootstrap() throws {
        let fs=FileManager.default
        // Foundation may present /private/var as /var. Normalize only the
        // test root, leaving the synthetic child link for Setup.state to reject.
        let base=directory.resolvingSymlinksInPath().appendingPathComponent("bootstrap-"+UUID().uuidString)
        let link=base.appendingPathComponent("link")
        let real=base.appendingPathComponent("s")
        try fs.createDirectory(at:base,withIntermediateDirectories:false)
        defer {try? fs.removeItem(at:base)}
        check(Setup.state(real) == .missing,"empty profile")
        try fs.createDirectory(at:real,withIntermediateDirectories:false)
        try fs.createSymbolicLink(at:link,withDestinationURL:real)
        check(Setup.state(real) == .present && Setup.state(link) == .unsafe,"reject symlinks")
        check(Setup.hostURL(Disk.systemExtension)?.path=="/Applications/fuse-t.app","canonical signed host")
        check(Setup.hostURL(Disk.previousExtension)==nil && Setup.hostURL(real.path)==nil,"no automatic launch from arbitrary paths")
        check(!Setup.matchesDirectory(Setup.container),"reject parent folder")
        check(!Setup.matchesDirectory(real),"reject other paths")
        check(Setup.needsLaunch(.missing,running:false),"launch when missing")
        check(!Setup.needsLaunch(.missing,running:true),"do not relaunch existing instance")
        for state in [Setup.DirectoryState.present,.inaccessible,.unsafe] {
            check(!Setup.needsLaunch(state,running:false),"no launch for existing or protected folders")
        }
        for state in [Setup.DirectoryState.present,.inaccessible,.unsafe,.missing] {
            let step=Setup.step(module:true,enabled:true,socket:false,installed:true,status:.notRegistered,reachable:nil,socketFolder:state)
            check(step == (state == .missing ? .createFolder : state == .unsafe ? .bootstrapFailure : .folder),"valid path before folder picker")
        }
        print("PASS FUSE-T bootstrapping, path selection, existing session and missing-folder recovery")
    }
    static func main() throws {
        try testBootstrap()
        let sd:Inventory.Info=["WholeDisk":true,"BusProtocol":"Secure Digital","VirtualOrPhysical":"Physical","Internal":true,"RemovableMedia":true]
        check(Inventory.isExternal(sd),"internal SD reader is removable")
        for (key,value) in [("RemovableMedia",false as Any),("BusProtocol","PCI"),("VirtualOrPhysical","Virtual"),("OSInternalMedia",true),("WholeDisk",false)] {
            var d=sd;d[key]=value;check(!Inventory.isExternal(d),"reject "+key)
        }
        var fallback=sd
        fallback["RemovableMedia"]=nil;fallback["Removable"]=true
        check(Inventory.isExternal(fallback),"alternate removable flag")
        check(Inventory.pendingCard(present:true,configured:false),"reader without IOMedia")
        check(!Inventory.pendingCard(present:false,configured:false) && !Inventory.pendingCard(present:true,configured:nil) && !Inventory.pendingCard(present:true,configured:true),"empty, unknown and configured slot")
        let placeholder=Inventory.slotNotice
        check(Inventory.display([],pending:true)==[placeholder] && Inventory.display([],pending:false).isEmpty,"slot visibility")
        for f in VolumeFormat.allCases {
            check(!f.supported(placeholder),"never format an unconfigured card")
            check(f.accepts("CARD_01"),"valid name")
            for name in ["","-unsafe","%noformat%","x/y","A\n",String(repeating:"Z",count:f.limit+1)] {
                check(!f.accepts(name),"reject invalid label")
            }
        }
        print("PASS format names, system disk and image exclusion")
        func route(_ module:Bool=true, _ enabled:Bool=true, _ socket:Bool=true,
                   _ installed:Bool=true, _ status:SMAppService.Status = .enabled,
                   _ reachable:Bool?=true) -> Setup.Step {
            Setup.step(module:module,enabled:enabled,socket:socket,installed:installed,status:status,reachable:reachable)
        }
        check(route(false) == .install && route(true,false) == .extensionSettings,"extension selection")
        check(route(true,true,false) == .folder && route(true,true,true,false) == .install,"required components")
        check(route(true,true,true,true,.notRegistered) == .register && route(true,true,true,true,.requiresApproval) == .approve,"daemon approval")
        check(route(true,true,true,true,.enabled,false) == .offline && route() == .finished,"driver handshake")
        print("PASS setup, permissions, missing components, approval and recovery")
        let id=Bundle.main.bundleIdentifier!
        check(id.hasPrefix("local.mountpoint.preview-"),"run only in the preview app")
        defer { UserDefaults.standard.removePersistentDomain(forName:id) }
        _=NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let supported = "de en es fr it pl pt tr ru uk hy hi zh-Hans zh-Hant ja ko".components(separatedBy:" ")
        check(Language.allCases.dropFirst().map(\.rawValue)==supported, "supported languages")
        check(Bundle.main.infoDictionary?["CFBundleLocalizations"] as? [String] == supported,"bundle languages")
        for lang in Language.allCases.dropFirst() {
            check(Language.preferred(["xx",lang.rawValue,"en"]) == lang,"language order "+lang.rawValue)
        }
        for tag in ["zh-Hant","zh_TW","ZH-hk","zh-MO","zh-Hant-CN"] {
            check(Language.preferred([tag,"en"]) == .zhHant,tag)
        }
        for tag in ["zh","zh_CN","zh-SG","zh-Hans-HK","zh-u-rg-tw"] {
            check(Language.preferred([tag,"en"]) == .zhHans,tag)
        }
        check(Language.preferred(["pt_BR","ko"]) == .pt,"region")
        check(Language.preferred(["xx","sv-SE"]) == .en,"fallback")
        check(Language.preferred(["RU_am"]) == .ru,"region")
        // Exercise both UI actions without adding a test app to macOS login items.
        var system: Login.Status = .notRegistered
        var requests=[Bool]()
        var next: Login.Status = .enabled
        var fail=false
        let login=Login(read:{system}, register:{
            requests.append(true)
            if fail {throw Failure(.loginFailed)}
            system=next
        },unregister:{
            requests.append(false)
            if fail {throw Failure(.loginFailed)}
            system = .notRegistered
        })
        let model=Session(login:login)
        let engine=Delegate(model:model)
        check(!model.loginSelected && model.loginNotice==nil && requests.isEmpty,"first launch must be manual")
        let menu=NSMenu()
        engine.toggleReleaseChecks()
        engine.menuNeedsUpdate(menu)
        check(engine.updates.timer == nil && menu.item(withTitle:tr(.autoUpdates))?.state == .off,"disable daily checks")
        engine.toggleReleaseChecks()
        check(engine.updates.timer != nil,"enable daily checks")
        engine.updates.timer?.invalidate()
        func startup(_ automatic: Bool) -> NSMenuItem {
            engine.menuNeedsUpdate(menu)
            return menu.item(withTitle:tr(.startup))!.submenu!.items[automatic ? 1 : 0]
        }
        check(startup(false).state == .on && requests.isEmpty,"menu activation changed login")
        engine.selectStartup(startup(true))
        check(model.loginSelected && startup(true).state == .on && requests == [true],"menu enable")
        engine.selectStartup(startup(true))
        check(requests == [true] && Session(login:login).loginSelected,"reopen must preserve opt-in")
        engine.selectStartup(startup(false))
        check(!model.loginSelected && startup(false).state == .on && requests == [true,false],"menu manual")
        check(!Session(login:login).loginSelected && requests == [true,false],"manual not persisted")
        system = .enabled
        model.refreshLogin()
        check(model.loginSelected,"external enable")
        system = .requiresApproval
        model.refreshLogin()
        check(!model.loginSelected && model.loginNotice==nil,"nag after disabling in System Settings")
        model.changeLogin(true)
        check(model.loginNotice == .approveLogin && requests == [true,false],"external approval")
        model.changeLogin(false)
        check(system == .notRegistered && model.loginNotice==nil,"cancel approval")
        next = .requiresApproval
        model.changeLogin(true)
        check(model.awaitingLoginApproval && model.loginNotice == .approveLogin,"pending confirmation")
        system = .enabled
        model.refreshLogin()
        check(model.loginNotice == nil && model.loginSelected,"approval refresh")
        fail=true
        model.changeLogin(false)
        check(model.loginSelected && model.loginNotice == .loginFailed,"failed disable must show actual status")
        fail=false
        model.changeLogin(false)
        check(!model.loginSelected && model.loginNotice==nil,"retry")
        fail=true
        model.changeLogin(true)
        check(!model.loginSelected && model.loginNotice == .loginFailed,"failed enable must stay manual")
        system = .notFound
        model.refreshLogin()
        check(!model.loginSelected && model.loginNotice == nil,"missing login item should default to manual")
        model.changeLogin(true)
        check(model.loginNotice == .loginUnavailable,"registration failure on new installation")
        next = .enabled
        fail=false
        model.changeLogin(true)
        check(model.loginSelected && model.loginNotice == nil,"first registration from notFound")
        model.changeLogin(false)
        check(!model.loginSelected && system == .notRegistered,"manual after first registration")
        system = .notRegistered; next = .enabled
        model.refreshLogin()
        print("PASS optional startup, menu actions, system changes, denied access, error recovery and relaunch")
        let uuid=UUID(uuidString:"12345678-1234-1234-1234-123456ABCDEF")!
        let size:Int64=125_067_853_824
        let card=MountRules.enrolled(uuid,size,.readWrite)
        let disk=Disk(id:"disk5s1",token:"1",bus:"Secure Digital",name:"",mount:"/Volumes/Untitled",size:size,free:108407431168,partition:uuid,physical:true,removable:true)
        let other=Disk(id:"disk8s1",token:"2",bus:"USB",name:"Archive 100% @ sauvegardes – длинное название 2026 / NTFS",mount:"/Volumes/Test",size:size,free:8276431168,partition:UUID(),physical:true,removable:true)
        model.disks=[disk];model.selected=disk.id;model.installingUpdate=true
        model.start(disk)
        check(!model.busy,"update must block new sessions")
        model.disks=[];model.selected="";model.installingUpdate=false
        var fixed=disk
        fixed.namingLanguage = .ru
        model.session=fixed
        model.issue=Failure(.interrupted)
        let original=fixed.label
        try testRules(disk,other,login)
        _=try MountRules.load().updating(MountPolicy(exceptions:[card]))
        let independent=Session(login:login)
        independent.session=fixed
        independent.changeLogin(true)
        independent.changeLogin(false)
        check(independent.policy.enabled && independent.policy.exception(for:disk)==card && independent.session==fixed && MountRules.load().policy.enabled,"login changed card settings or session")
        print("PASS independent automatic card profile and startup mode")
        for lang in Language.allCases where lang != .system {
            engine.menuNeedsUpdate(menu)
            let sub=menu.item(withTitle:tr(.language))!.submenu!
            let item=sub.items.first { ($0.representedObject as? String)==lang.rawValue }!
            engine.chooseLanguage(item)
            check(Language.current==lang && Language.load()==lang,"selection not persisted")
            check(model.session?.label==original && model.error==lang.text(.interrupted),"language changed a live path or stale error")
            engine.menuNeedsUpdate(menu)
            check(menu.items.contains(where:{$0.title==tr(.quit)}),"untranslated menu")
            check(menu.item(withTitle:tr(.checkUpdates))?.action == #selector(Delegate.manualReleaseCheck),"check for updates")
            check(menu.item(withTitle:tr(.autoUpdates))?.state == .on,"daily check preference")
            check(menu.item(withTitle:tr(.language))!.submenu!.items.filter({$0.state == .on}).map(\.title)==[lang.name],"selection")
            try checkStrings(lang)
            let prefix=lang.rawValue+"-"
            check(startup(false).title==tr(.manualStart) && startup(true).title==tr(.login),"startup translation")
            let demo=Session(rule:MountRules(prefs:.standard,policy:MountPolicy()),login:login)
            demo.changeLogin(false)
            try snapshot(Dashboard(model:demo),prefix+"manualStartup",true)
            next = .requiresApproval
            demo.changeLogin(true)
            try snapshot(Dashboard(model:demo),prefix+"pending")
            system = .enabled; next = .enabled
            demo.refreshLogin()
            try snapshot(Dashboard(model:demo),prefix+"empty")
            let data=ExternalVolume(id:"disk5s1",name:"",kind:"MS-DOS (FAT)",path:"",size:62532878336,status:.unconfirmedFS)
            let sd=ExternalDrive(id:"disk5",token:"123456",bus:"Secure Digital",hardware:"Built In SDXC Reader",size:62534975488,removable:true,volumes:[data],restriction:nil,layout:["sample"],sector:512)
            demo.external=[Inventory.slotNotice]
            try snapshot(Dashboard(model:demo),prefix+"reader",true)
            check(Inventory.display([sd],pending:true)==[sd],"real device replaces reader notice")
            demo.external=[sd]
            try snapshot(Dashboard(model:demo),prefix+"native",true)
            try snapshot(FormatSheet(model:demo,disk:sd),prefix+"format")
            try snapshot(MediaList(model:demo),prefix+"media")
            demo.external=[]
            let nt=Disk(id:"disk4s2",token:"42",bus:"USB",name:"Untitled",mount:"/Volumes/Untitled",size:256042336256,free:150700000000,partition:UUID(),physical:true,removable:false,volumeUUID:UUID())
            demo.disks=[nt];demo.selected=nt.id
            if nt.canCheckJournal {
                let receipt=JournalTicket(disk:nt,root:sd,offset:1048576,signature:42)
                check(receipt.valid(nt),"current NTFS insertion")
                var changed=nt
                changed.volumeUUID=UUID()
                check(!receipt.valid(changed),"rejected changed NTFS identity")
                changed=nt;changed.hasWriteAccess=false
                check(!changed.canCheckJournal,"physical write protection")
            }
            demo.issue=Failure(.ntfsCheck)
            try snapshot(Dashboard(model:demo),prefix+"journalCheck",true)
            demo.issue=nil
            demo.journalStatus = .journalReady
            try snapshot(Dashboard(model:demo),prefix+"journalReady")
            try snapshot(JournalSheet(model:demo,disk:nt),prefix+"journal",true)
            demo.journalStatus=nil
            demo.issue=Failure(.journalUnsafe)
            demo.selected="disk5s2"
            check(demo.issue==nil,"clear stale journal guidance when changing drives")
            var part=Disk(id:"disk4s1",token:"4",bus:"USB",name:"MountPoint disk4s1",mount:"",size:size,free:-1,partition:UUID(),physical:true,removable:true,family:"Linux")
            demo.disks=[part];demo.selected=part.id
            demo.approvedTokens=[part.token]
            try snapshot(Dashboard(model:demo),prefix+"linux",true)
            demo.approvedTokens=[]
            demo.start(part,automatic:true)
            check(!demo.busy,"unapproved guest must not fall back to a password prompt")
            part.family="Btrfs";part.readOnly=true;demo.session=part
            demo.destination=URL(fileURLWithPath:"/Volumes/"+part.label)
            try snapshot(Dashboard(model:demo),prefix+"readOnly")
            demo.session=nil;demo.destination=nil
            demo.rule=MountRules(prefs:.standard,policy:MountPolicy(exceptions:[card]))
            demo.disks=[disk]; demo.selected=disk.id
            demo.approvedTokens=[disk.token]
            demo.rule=MountRules(prefs:.standard,policy:MountPolicy(standard:.readOnly,exceptions:[card,other.preference(.manual)!,part.preference(.readWrite)!]))
            try snapshot(ExceptionsPanel(model:demo),prefix+"exceptions",true)
            demo.disks=[other];demo.selected=other.id
            try snapshot(Dashboard(model:demo),prefix+"usb")
            var protected=other
            protected.hasWriteAccess=false
            demo.disks=[protected]
            try snapshot(Dashboard(model:demo),prefix+"protected",true)
            demo.disks=[]; demo.selected=""
            try snapshot(Dashboard(model:demo),prefix+"disconnected",true)
            demo.rule=MountRules(prefs:.standard,policy:MountPolicy(exceptions:[card]))
            demo.disks=[disk];demo.selected=disk.id
            try snapshot(Dashboard(model:demo),prefix+"ready")
            demo.disks.append(other)
            demo.issue=Failure(.finderFailed)
            demo.issue?.suffix = .checkUtility
            demo.loginError=true
            try snapshot(Dashboard(model:demo),prefix+"warning",true)
            demo.loginError=false; demo.issue=nil
            demo.session=disk; demo.noPassword=true
            try snapshot(Dashboard(model:demo),prefix+"connecting")
            demo.destination=URL(fileURLWithPath:"/Volumes/"+disk.label)
            demo.freeNow=90_200_000_000
            checkWindow(demo,lang)
            let ordinary=demo.destination
            demo.destination=URL(fileURLWithPath:Disk.sidebarPath,isDirectory:true)
            try snapshot(Dashboard(model:demo),prefix+"sidebar")
            demo.destination=ordinary
            try snapshot(Dashboard(model:demo),prefix+"active",true)
            try snapshot(Dashboard(model:demo),prefix+"light")
            demo.closing=true
            try snapshot(Dashboard(model:demo),prefix+"ejecting")
            demo.closing=false; demo.session=other; demo.noPassword=false
            try snapshot(Dashboard(model:demo),prefix+"external",true)
            demo.session=nil; demo.disks=[]; demo.destination=nil; demo.finished=true; demo.ejected=true
            try snapshot(Dashboard(model:demo),prefix+"ejected")
            try snapshot(SafeNotice(name:disk.label),prefix+"toast",true)
            try snapshot(HelpPanel(model:demo),prefix+"help",true)
            try snapshot(HelpPanel(model:demo),prefix+"helpLight")
            try snapshot(HelpPanel(model:demo),prefix+"manual")
            demo.finished=false; demo.ejected=false
            demo.scanFailure=Failure(.locked)
            try snapshot(Dashboard(model:demo),prefix+"locked")
            demo.scanFailure=nil
            demo.disks=[disk]; demo.selected=disk.id
            demo.rule=MountRules(prefs:.standard,policy:MountPolicy())
            try snapshot(Dashboard(model:demo),prefix+"pair")
            demo.approvedTokens=[]
            demo.rule=MountRules(prefs:.standard,policy:MountPolicy(exceptions:[card]))
            demo.issue=Failure(.interrupted)
            try snapshot(Dashboard(model:demo),prefix+"interrupted")
            for key in [Phrase.confirmAll,.confirmVolume,.enableTitle,.stillConnected] {
                let alert=NSAlert()
                alert.messageText=key == .enableTitle ? tr(.enableTitle,disk.title) : tr(key)
                alert.informativeText=(key == .stillConnected ? "" : disk.medium+"  "+amount(size)+"  "+disk.id+"\n\n")+tr(key == .confirmAll || key == .confirmVolume ? .writeWarning : key == .stillConnected ? .beforeQuit : .enableDetail)
                alert.addButton(withTitle:tr(key == .confirmAll || key == .confirmVolume ? .applyRule : key == .stillConnected ? .back : .connect))
                if key != .stillConnected { alert.addButton(withTitle:tr(.cancel)) }
                alert.layout()
                let frame=alert.window.frame
                check(frame.width<700 && frame.height<710,"alert overflow \(lang) \(key) \(frame)")
                print(prefix+key.rawValue,Int(frame.width),Int(frame.height))
            }
        }
        model.language = .system
        check(Language.load() == .system && Language.current == Language.preferred(Locale.preferredLanguages),"system language")
        print("PASS menus, live switching, stable path, formatting, dialogs and offscreen window layouts")
    }
}
#endif
