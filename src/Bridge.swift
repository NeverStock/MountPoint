// SPDX-License-Identifier: GPL-2.0-or-later
#if BRIDGE_PANEL || BRIDGE_UI_TEST
import SwiftUI
#endif
import AppKit
import Combine
import ServiceManagement

let appVersion = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.6.0"
#if !BRIDGE_PANEL
final class Session: ObservableObject {
    @Published var disks:[Disk] = []
    @Published var selected = "" {didSet {if oldValue != selected {resetJournal();if !selected.isEmpty {clearJournalFailure()}}}}
    @Published var refreshing = false
    @Published var session: Disk?
    @Published var destination: URL?
    @Published var closing = false
    @Published var ejected = false
    private var source: Disk.Published?
    var showEjected: ((String)->Void)?
    @Published var language = Language.load() {
        didSet { language.save() }
    }
    @Published var issue: Failure?
    @Published var scanFailure: Failure?
    var error: String {
        if issue?.key == .ntfsCheck,issue?.suffix==nil,device?.canCheckJournal==true {
            return tr(.journalHint)
        }
        return issue?.text ?? ""
    }
    var scanIssue: String { scanFailure?.text ?? "" }
    var remoteDialog = false
    @Published var installingUpdate=false
    @Published var checkingRelease=false
    @Published var newVersion:String?
    var onCheckRelease:(()->Void)?
    func checkRelease() {onCheckRelease?()}
    @Published var confirmation:Disk?
    @Published var promptOnly=false
    @Published var configuring=false
    @Published var changeRequest:RuleChange?
    @Published var help=false
    @Published var finished = false
    @Published var detached = false
    private var partitions:PartitionEvents?
    var policy:MountPolicy {rule.policy}
    func refreshButton() {resetJournal();finished=false; formatted=false; issue=nil;updateMedia(delay:0); refresh()}
    var device:Disk? { session ?? disks.first(where:{$0.id == selected}) }
    var busy:Bool { session != nil || formatting || journalActive }
    @Published var external:[ExternalDrive]=[]
    @Published var mediaError=false
    @Published var formatting=false
    @Published var formatted=false
    @Published var listing=false
    @Published var eraseTarget:ExternalDrive?
    @Published var journalStatus:Phrase?
    @Published var journalTarget:Disk?
    private var ticket:JournalTicket?
    var journalActive:Bool {journalStatus == .journalChecking || journalStatus == .journalWorking}
    private func clearJournalFailure() {
        if let key=issue?.key,[Phrase.ntfsCheck,.journalUnsafe,.journalFailed,.journalRestore,.journalOpen].contains(key) {
            issue=nil
        }
    }
    private func resetJournal() {
        guard !journalActive else {return}
        ticket=nil
        journalStatus=nil
    }
    func checkJournal(_ disk:Disk) {
        guard visible,!busy,!installingUpdate,!refreshing,!configuring,!remoteDialog,
              device==disk,disk.canCheckJournal else {return}
        resetJournal()
        issue=nil;finished=false;formatted=false
        journalStatus = .journalChecking
        rule.mark(disk)
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result {try NTFSJournal.preview(disk)}
            DispatchQueue.main.async {
                self.journalStatus=nil
                if disk.matches() && self.device?.token==disk.token {
                    switch result {
                    case .success(let ticket):
                        self.ticket=ticket
                        self.journalStatus=ticket==nil ? .journalClean:.journalReady
                    case .failure(let error):self.issue=Failure.from(error)
                    }
                } else {self.issue=Failure(.changed)}
                self.updateMedia(delay:0)
                self.refresh()
            }
        }
    }
    func repairJournal(_ disk:Disk,backup:Bool) {
        guard backup,visible,remoteDialog,!busy,!installingUpdate,!refreshing,!configuring,
              device==disk,journalStatus == .journalReady,let current=ticket,current.valid(disk) else {
            if !busy {resetJournal();issue=Failure(.changed)}
            return
        }
        ticket=nil
        issue=nil;finished=false;formatted=false
        journalStatus = .journalWorking
        withheldRoot=(current.root.id,current.root.token)
        rule.mark(disk)
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result {try NTFSJournal.recover(current)}
            DispatchQueue.main.async {
                self.journalStatus=nil
                switch result {
                case .success:self.journalStatus = .journalDone
                case .failure(let error):self.issue=Failure.from(error)
                }
                self.updateMedia(delay:0)
                self.refresh()
            }
        }
    }
    private var inventoryObserver:PartitionEvents?
    private var inventoryJob:DispatchWorkItem?
    private var slotWatch:DispatchSourceTimer?
    private var physical:[ExternalDrive]=[]
    private var pendingCard=false
    private func publishDrives() {
        let items=Inventory.display(physical,pending:pendingCard)
        if items != external {external=items}
    }
    // Failed initialization emits no Disk Arbitration event. While the window
    // is on screen only, sample two reader flags without launching diskutil.
    private func observeReader() {
        guard let pending=Inventory.cardInReader() else {return}
        pendingCard=pending
        publishDrives()
        let timer=DispatchSource.makeTimerSource(queue:.main)
        timer.schedule(deadline:.now()+3,repeating:3,leeway:.milliseconds(600))
        timer.setEventHandler { [weak self] in
            guard let self,self.visible,!self.formatting,!self.journalActive else {return}
            let current=Inventory.cardInReader() == true
            if current != self.pendingCard {
                self.pendingCard=current
                self.publishDrives()
            }
        }
        slotWatch=timer
        timer.resume()
    }
    private var inventoryScanning=false, inventoryPending=false
    private var withheldRoot:(id:String,token:String)?
    func updateMedia(delay:TimeInterval=0.24) {
        guard visible,!formatting,!journalActive else {return}
        inventoryJob?.cancel()
        let job=DispatchWorkItem { [weak self] in self?.scanMedia() }
        inventoryJob=job
        DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:job)
    }
    private func scanMedia(){
        guard visible,!formatting,!journalActive else {return}
        if inventoryScanning {inventoryPending=true;return}
        inventoryScanning=true
        DispatchQueue.global(qos:.userInitiated).async {
            let result=try? Inventory.scan()
            DispatchQueue.main.async {
                self.inventoryScanning=false
                if self.inventoryPending {self.inventoryPending=false;self.updateMedia(delay:0);return}
                guard self.visible,!self.formatting,!self.journalActive else {return}
                self.mediaError=result==nil
                self.physical=result ?? []
                self.pendingCard=Inventory.cardInReader() == true
                self.publishDrives()
                if let target=self.eraseTarget,!self.external.contains(where:{$0.stamp==target.stamp}) {
                    self.eraseTarget=nil;self.issue=Failure(.changed)
                }
            }
        }
    }
    func format(_ target:ExternalDrive,_ request:FormatRequest) {
        guard !busy,!installingUpdate,!refreshing,!configuring,visible,
              external.contains(where:{$0.stamp==target.stamp}),request.valid(for:target)
        else {issue=Failure(.changed);return}
        resetJournal()
        formatting=true;formatted=false;finished=false;issue=nil
        withheldRoot=(target.id,target.token)
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result {try DiskFormat.perform(request,on:target)}
            DispatchQueue.main.async {
                self.formatting=false
                switch result {
                case .success:self.formatted=true
                case .failure(let error):self.issue=Failure.from(error)
                }
                self.updateMedia(delay:0)
                self.refresh()
            }
        }
    }
    @Published var rule: MountRules
    private let login: Login
    @Published var loginStatus: Login.Status
    @Published var loginError = false
    @Published private(set) var awaitingLoginApproval = false
    var loginSelected: Bool { loginStatus == .enabled || awaitingLoginApproval }
    var loginNotice: Phrase? {
        if loginError { return loginStatus == .notFound ? .loginUnavailable : .loginFailed }
        if awaitingLoginApproval { return .approveLogin }
        return nil
    }
    @Published var automatic = false
    @Published var approvedTokens=Set<String>()
    @Published var noPassword=false
    @Published var freeNow:Int64?
    // An occluded dashboard needs neither a statfs nor a redraw.
    private var visible=false
    private var spaceTimer: Timer?
    private var querying: Disk.Published?
    private var lastQuery: TimeInterval = 0
    var onSpace: ((Int64)->Void)?
    func setVisible(_ shown:Bool) {
        guard visible != shown else {return}
        visible=shown
        #if !BRIDGE_UI_TEST && !BRIDGE_IMAGE_TEST
        if shown {
            observeReader()
            inventoryObserver=PartitionEvents(allMedia:true) { [weak self] _ in self?.updateMedia() }
            updateMedia(delay:0)
        } else {
            slotWatch?.cancel();slotWatch=nil;pendingCard=false;physical=[]
            inventoryObserver=nil;inventoryJob?.cancel();external=[]
        }
        #endif
        updateSpaceTimer()
    }
    private func updateSpaceTimer() {
        spaceTimer?.invalidate()
        spaceTimer=nil
        guard visible, destination != nil, !closing else {return}
        checkSpace()
        let timer=Timer.scheduledTimer(withTimeInterval:30,repeats:true) { [weak self] _ in
            self?.checkSpace()
        }
        timer.tolerance=5
        spaceTimer=timer
    }
    func checkSpace() {
        guard let dest=destination, let original=source, querying==nil, !closing,
              ProcessInfo.processInfo.systemUptime-lastQuery>2 || lastQuery==0 else {return}
        querying=original
        lastQuery=ProcessInfo.processInfo.systemUptime
        DispatchQueue.global(qos:.utility).async {
            var stat=statfs()
            let available:Int64? = statfs(dest.path,&stat)==0 ? Int64(stat.f_bavail)*Int64(stat.f_bsize) : nil
            DispatchQueue.main.async {
                guard self.querying==original else {return}
                self.querying=nil
                guard self.source==original, self.destination==dest, !self.closing, let available else {return}
                if self.freeNow != available {self.freeNow=available}
                self.onSpace?(available)
            }
        }
    }
    var presentWindow: (() -> Void)?
    private var pending = false
    private var listeners = [NSObjectProtocol]()
    private var retryScan: DispatchWorkItem?
    private var retryBudget=0
    private var listening=false
    init(rule:MountRules = .load(), login:Login = .system) {
        self.login=login
        self.loginStatus=login.read()
        self.rule=rule
    }
    func listen() {
        guard !listening else { return }
        listening=true
        #if (!BRIDGE_IMAGE_TEST && !BRIDGE_UI_TEST) || BRIDGE_GUEST_TEST
        partitions=PartitionEvents { [weak self] id in
            guard let self else {return}
            if let disk=self.session {
                if disk.foreign && disk.id==id && !disk.matches() {self.stop()}
            } else { self.schedule() }
        }
        #endif
        let hub=NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didMountNotification,NSWorkspace.didUnmountNotification, NSWorkspace.didWakeNotification,NSWorkspace.sessionDidBecomeActiveNotification] {
            let observer=hub.addObserver(forName:event,object:nil,queue:.main) { [weak self] _ in
                guard let self else {return}
                self.updateMedia()
                guard !self.busy else {return}
                self.retryBudget=2
                self.schedule()
            }
            listeners.append(observer)
        }
        retryBudget=2
        refresh(silent:true)
    }
    deinit {
        for observer in listeners {NSWorkspace.shared.notificationCenter.removeObserver(observer)}
        spaceTimer?.invalidate()
        retryScan?.cancel()
    }
    // Debounce a burst of system events. Only a transient metadata failure
    // can request a bounded retry. Idle time never schedules another scan.
    func schedule(delay: TimeInterval = 0.45) {
        retryScan?.cancel()
        let next=DispatchWorkItem { [weak self] in self?.refresh(silent:true) }
        retryScan=next
        DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:next)
    }
    func changePolicy(_ change:RuleChange) {
        var next=policy
        guard next.apply(change,device:device,disks:disks), next != policy else {return}
        do {
            let saved=try rule.updating(next)
            // Never remount a volume just because its future policy changed.
            for d in disks where policy.mode(for:d,in:disks) != next.mode(for:d,in:disks) {
                saved.mark(d)
            }
            rule=saved
            if issue?.key == .saveChoice {issue=nil}
        } catch { issue=Failure(.saveChoice) }
    }
    func dialogChanged(_ open:Bool) {
        guard remoteDialog != open else {return}
        remoteDialog=open
        if !open, !busy, rule.eligible(disks) != nil {schedule()}
    }
    func refreshLogin() {
        let current = login.read()
        if current != loginStatus {
            loginStatus=current
            loginError=false
        }
        // A user disabling startup in System Settings is choosing manual
        // launch. Only request approval after an explicit opt-in here.
        if current != .requiresApproval && awaitingLoginApproval {
            awaitingLoginApproval=false
        }
    }
    func changeLogin(_ on:Bool) {
        let failed: Bool
        do { try login.set(on); failed=false }
        catch { failed=true }
        refreshLogin()
        awaitingLoginApproval = on && loginStatus == .requiresApproval
        let applied = on ? loginStatus == .enabled : loginStatus == .notRegistered || (loginStatus == .notFound && !failed)
        loginError = !applied && !awaitingLoginApproval
    }
    private var scanning = false
    var refreshInProgress:Bool {scanning || retryScan != nil}
    func refresh(silent:Bool=false) {
        guard !busy else { return }
        retryScan?.cancel()
        retryScan=nil
        if scanning { pending=true; return }
        scanning=true
        if !silent { refreshing=true }
        DispatchQueue.global(qos:silent ? .utility : .userInitiated).async {
            let r = Result { try Disk.scan() }
            #if BRIDGE_IMAGE_TEST
            let approvals=Set<String>()
            #else
            let approvals = Set(((try? r.get()) ?? []).filter { $0.approved() }.map { $0.token })
            #endif
            DispatchQueue.main.async {
                self.scanning=false
                if self.refreshing {self.refreshing=false}
                guard !self.busy else { return }
                if self.pending {
                    self.pending=false; self.refresh(silent:true)
                    return
                }
                do {
                    let found=try r.get()
                    self.retryBudget=0
                    if let d=self.device, !found.contains(where:{$0.token==d.token}), self.issue?.key == .notApproved {
                        self.issue=nil
                    }
                    // Formatting may generate multiple DA events. Do not automatically
                    // reopen the new filesystem until this physical insertion ends.
                    if let root=self.withheldRoot {
                        if (try? Disk.identify(root.id))==root.token {
                            for d in found where d.id==root.id || d.id.hasPrefix(root.id+"s") {self.rule.mark(d)}
                        } else {self.withheldRoot=nil;self.formatted=false}
                    }
                    if let d=self.device,!found.contains(where:{$0.id==d.id && $0.token==d.token}) {
                        self.resetJournal()
                        if found.contains(where:{$0.id==d.id}) {self.clearJournalFailure()}
                    }
                    if self.disks != found {self.disks=found}
                    if self.approvedTokens != approvals {self.approvedTokens=approvals}
                    if self.scanFailure != nil {self.scanFailure=nil}
                    let id=found.contains(where:{$0.id==self.selected}) ? self.selected : (found.first?.id ?? "")
                    if self.selected != id {self.selected=id}
                    if !self.disks.isEmpty && self.ejected { self.finished=false; self.ejected=false }
                    guard !self.remoteDialog, self.confirmation == nil, !self.configuring, self.changeRequest == nil,
                          let d=self.rule.eligible(self.disks) else { return }
                    self.selected=d.id
                    self.start(d,automatic:true,readOnly:self.policy.mode(for:d,in:self.disks) == .readOnly)
                } catch {
                    if !self.disks.isEmpty {self.disks=[]}
                    if !self.selected.isEmpty {self.selected=""}
                    let failure=Failure.from(error)
                    if self.retryBudget>0 && [.listFailed,.noID,.verify,.commandFailed,.unsupported].contains(failure.key) {
                        self.retryBudget-=1
                        self.schedule(delay:self.retryBudget==1 ? 1 : 3)
                    } else {self.scanFailure=failure}
                }
            }
        }
    }
    func start(_ proposed:Disk, automatic:Bool=false, prompt:Bool=false,readOnly:Bool=false) {
        if automatic {
            guard rule.eligible(disks)==proposed,
                  readOnly == (policy.mode(for:proposed,in:disks) == .readOnly) else {return}
        }
        guard !installingUpdate, !busy, !refreshing, proposed==device else { return }
        guard readOnly ? proposed.foreign : proposed.hasWriteAccess else {return}
        resetJournal()
        var chosen = proposed
        chosen.readOnly=readOnly
        chosen.namingLanguage = .current
        let disk = chosen
        let useService = disk.physical && !prompt && approvedTokens.contains(disk.token)
        rule.mark(disk)
        #if !BRIDGE_IMAGE_TEST
        if automatic && !useService {
            let previouslyEmpty=error.isEmpty
            issue=Failure(.notApproved)
            if previouslyEmpty { presentWindow?() }
            return
        }
        #endif
        noPassword=useService
        freeNow=nil
        self.automatic=automatic
        session=disk; issue=nil; finished=false; detached=false; ejected=false; source=nil
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result {
                try disk.serve(paired:useService,ready:{ path,source in
                    DispatchQueue.main.async {
                        if disk.foreign {
                            var active=disk
                            active.family=path.lastPathComponent.split(separator:" ").last.map(String.init)
                            self.session=active
                        }
                        self.destination=path; self.source=source
                        if disk.foreign && !disk.matches() { self.stop() }
                        #if !BRIDGE_IMAGE_TEST || BRIDGE_WINDOW_TEST
                        self.updateSpaceTimer()
                        #endif
                    }
                },closing:{ delayed in
                    DispatchQueue.main.async {
                        if !self.closing {self.closing=true; self.updateSpaceTimer()}
                        if delayed {
                            self.issue=Failure(.delayed)
                            self.presentWindow?()
                        }
                    }
                })
            }
            DispatchQueue.main.async {
                self.spaceTimer?.invalidate(); self.spaceTimer=nil
                self.querying=nil; self.lastQuery=0
                let publishedName=self.session?.label ?? disk.label
                self.noPassword=false; self.freeNow=nil
                self.destination=nil; self.source=nil; self.closing=false; self.session=nil; self.automatic=false
                switch result {
                case .success(let completion):
                    self.finished=true; self.issue=nil
                    self.detached = completion == .detached
                    self.ejected = completion == .ejected
                    if self.ejected { self.showEjected?(publishedName) }
                case .failure(let failure): self.issue=Failure.from(failure); self.presentWindow?()
                }
                self.updateMedia()
                self.refresh()
            }
        }
    }
    func showFolder() {
        guard let path=destination else { return }
        NSWorkspace.shared.open(path, configuration:.init()) { _,err in
            if err != nil { DispatchQueue.main.async { self.issue=Failure(.revealFailed) } }
        }
    }
    func stop() {
        guard let path=destination, let expected=source, !closing else { return }
        let readOnly=session?.readOnly==true
        closing=true; issue=nil
        updateSpaceTimer()
        DispatchQueue.global(qos:.userInitiated).async {
            if Disk.published(path.path,readOnly:readOnly) == expected && (try? run("/sbin/umount",[path.path])) == nil {
                DispatchQueue.main.async {
                    if self.destination == path && self.source == expected {
                        self.issue=Failure(.stopFailed)
                        self.closing=false
                        self.updateSpaceTimer()
                    }
                }
            }
        }
    }
}
#if !BRIDGE_IMAGE_TEST || BRIDGE_WINDOW_TEST
final class Delegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model: Session
    init(model:Session = Session()) {
        self.model=model
        super.init()
    }
    private var status: NSStatusItem!
    private lazy var panel = PanelHost(model:model)
    private var updateQueued=false
    private var previousSymbol=""
    private var previousTooltip=""
    private weak var freeItem: NSMenuItem?
    private var observer: AnyCancellable?
    var settingUp=false
    let updates=UpdateMonitor()
    private var startedAsLoginItem = false
    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        startedAsLoginItem = event?.paramDescriptor(forKeyword:AEKeyword(keyAEPropData))?.enumCodeValue == AEKeyword(keyAELaunchedAsLogInItem) ||
            event?.paramDescriptor(forKeyword:AEKeyword(keyAELaunchedAsLogInItem)) != nil
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        model.onCheckRelease={ [weak self] in self?.manualReleaseCheck() }
        scheduleReleaseCheck()
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate=self
        status.menu=menu
        model.presentWindow={ [weak self] in self?.show() }
        model.showEjected={ [weak self] name in self?.panel.notice(name) }
        model.onSpace={ [weak self] free in self?.freeItem?.title=tr(.free,amount(free)) }
        observer=model.objectWillChange.sink { [weak self] _ in
            guard let self, !self.updateQueued else {return}
            self.updateQueued=true
            DispatchQueue.main.async { [weak self] in
                self?.updateQueued=false
                self?.updateIcon()
            }
        }
        updateIcon()
        if !startedAsLoginItem && !CommandLine.arguments.contains("--background") &&
            !UserDefaults.standard.bool(forKey:Setup.marker) {
            configure()
            return
        }
        model.listen()
        if !startedAsLoginItem && !CommandLine.arguments.contains("--background") {
            show()
        }
    }
    func updateIcon() {
        let writing=model.destination != nil
        let warning = !model.error.isEmpty
        panel.update()
        let symbol = warning ? "exclamationmark.triangle" : (model.closing ? "eject.circle" : (model.device?.mediaIcon ?? .external).symbol(filled:writing))
        let mode:Phrase = warning ? .check : (writing ? (model.session?.readOnly==true ? .readonly:.enabled) : (model.busy ? .connecting : (model.device == nil && model.policy.enabled ? .waiting : .manual)))
        let display=tr(model.closing ? .ejecting : (model.finished && model.ejected ? .safe : mode))
        let tip="MountPoint  "+display
        if previousSymbol != symbol || previousTooltip != tip {
            previousSymbol=symbol; previousTooltip=tip
            status.button?.image=NSImage(systemSymbolName:symbol,accessibilityDescription:tip)
            status.button?.toolTip=tip
        }
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func add(_ text:String, _ action:Selector?=nil, checked:Bool=false) {
            let item=NSMenuItem(title:text,action:action,keyEquivalent:"")
            item.target=self; item.state=checked ? .on : .off
            menu.addItem(item)
        }
        add("MountPoint "+appVersion)
        if model.journalActive,let state=model.journalStatus {add(tr(state))}
        else if model.formatting { add(tr(.formatting)) }
        else if let d=model.session {
            add(d.label+"  "+tr(model.closing ? .ejecting : (model.destination == nil ? .connecting : d.readOnly ? .readonly : .writable)))
        } else if !model.error.isEmpty { add(tr(.check)) }
        else if model.finished { add(tr(model.ejected ? .safe : model.detached ? .detached : .ejectFinder)) }
        else if model.device == nil && model.policy.enabled { add(tr(.waiting)) }
        if model.destination != nil && !model.closing {
            if let free=model.freeNow ?? model.session?.free, free>=0 {
                add(tr(.free,amount(free)))
                freeItem=menu.items.last
            }
            model.checkSpace()
            if model.noPassword { add(tr(.nopass)) }
            add(tr(.show),#selector(reveal))
            add(tr(.eject),#selector(finish))
        }
        menu.addItem(.separator())
        add(tr(.openApp),#selector(show))
        if !model.busy && !settingUp {
            add(tr(.setupTitle),#selector(configure))
            add(tr(.setupUpdate),#selector(prepareUpdate))
            add(tr(.setupDisable),#selector(prepareRemoval))
        }
        add(tr(.defaultMode)+"  "+model.policy.standard.title)
        model.refreshLogin()
        let startupMenu=NSMenu(title:tr(.startup))
        for (key,automatic) in [(Phrase.manualStart,false),(.login,true)] {
            let option=NSMenuItem(title:tr(key),action:#selector(selectStartup(_:)),keyEquivalent:"")
            option.target=self
            option.representedObject=automatic
            option.state=model.loginSelected == automatic ? .on : .off
            startupMenu.addItem(option)
        }
        let startupItem=NSMenuItem(title:startupMenu.title,action:nil,keyEquivalent:"")
        startupItem.submenu=startupMenu
        menu.addItem(startupItem)
        let languages=NSMenu(title:tr(.language))
        for lang in Language.allCases {
            let item=NSMenuItem(title:lang.name,action:#selector(chooseLanguage(_:)),keyEquivalent:"")
            item.target=self
            item.representedObject=lang.rawValue
            item.state=model.language == lang ? .on : .off
            languages.addItem(item)
            if lang == .system { languages.addItem(.separator()) }
        }
        let item=NSMenuItem(title:languages.title,action:nil,keyEquivalent:"")
        item.image=NSImage(systemSymbolName:"globe",accessibilityDescription:languages.title)
        item.submenu=languages
        menu.addItem(item)
        menu.addItem(.separator())
        if model.installingUpdate {
            add(tr(.updateProgress))
        } else if updates.checking {
            add(tr(.updateChecking))
        } else if !settingUp {
            add(model.newVersion.map{tr(.updateAvailable,$0)} ?? tr(.checkUpdates),#selector(manualReleaseCheck))
        }
        add(tr(.autoUpdates),#selector(toggleReleaseChecks),checked:updates.preferences.enabled)
        menu.addItem(.separator())
        add(tr(.quit),#selector(quit))
    }
    @objc func chooseLanguage(_ sender:NSMenuItem) {
        if let raw=sender.representedObject as? String, let lang=Language(rawValue:raw) {
            model.language=lang
        }
    }
    @objc func show() {
        guard !settingUp else {return}
        model.refreshLogin()
        model.updateMedia(delay:0)
        panel.present()
        if updates.deferredOffer != nil {
            DispatchQueue.main.async { [weak self] in self?.presentDeferredOffer() }
        }
        if !model.busy && !model.refreshInProgress {model.refresh(silent:true)}
    }
    @objc func selectStartup(_ sender:NSMenuItem) {
        guard let automatic=sender.representedObject as? Bool else {return}
        model.changeLogin(automatic)
        if model.loginNotice != nil { show() }
    }
    @objc func reveal() { model.showFolder() }
    @objc func finish() { model.stop() }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool) -> Bool {
        show()
        return true
    }
    func applicationDidBecomeActive(_ notification:Notification) { model.refreshLogin() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.formatting || model.journalActive {show();return .terminateCancel}
        if model.installingUpdate {
            updates.progress?.window.makeKeyAndOrderFront(nil)
            return .terminateCancel
        }
        if model.busy {
            show()
            let alert=NSAlert()
            alert.messageText=tr(.stillConnected)
            alert.informativeText=tr(.beforeQuit)
            alert.addButton(withTitle:tr(.back))
            alert.runModal()
            return .terminateCancel
        }
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { false }
}
#endif
#endif
#if BRIDGE_PANEL || BRIDGE_UI_TEST
private let successInk = Color(nsColor: NSColor(name:nil) { appearance in
    appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        ? NSColor.systemGreen : NSColor(srgbRed:0.025,green:0.41,blue:0.21,alpha:1)
})
private let warningInk = Color(nsColor: NSColor(name:nil) { appearance in
    appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        ? NSColor.systemOrange : NSColor(srgbRed:0.62,green:0.28,blue:0.025,alpha:1)
})
struct SafeNotice: View {
    let name: String
    var body: some View {
        HStack(spacing:13) {
            Image(systemName:"checkmark.circle.fill").font(.system(size:28)).foregroundStyle(successInk)
            VStack(alignment:.leading,spacing:3) {
                Text(tr(.safe)).font(.headline).fixedSize(horizontal:false,vertical:true)
                Text(name).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }.frame(width:310,alignment:.leading).padding(18).background(.regularMaterial,in:RoundedRectangle(cornerRadius:18))
    }
}

struct HelpPanel: View {
    @ObservedObject var model: DashboardModel
    private var steps: [(String,Phrase)] {
        [("externaldrive.badge.plus",.help1),
         ("folder",.help2),("eject",.help3)]
    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:12) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:52,height:52).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:3) {
                    Text(tr(.how)).font(.title2.weight(.semibold))
                    Text(tr(.subtitle)).font(.callout).foregroundStyle(.secondary)
                }
            }
            ForEach(steps.indices,id:\.self) { i in
                HStack(alignment:.firstTextBaseline,spacing:12) {
                    Image(systemName:steps[i].0).font(.title3).foregroundStyle(.tint)
                        .frame(width:24).accessibilityHidden(true)
                    Text(tr(steps[i].1)).fixedSize(horizontal:false,vertical:true)
                }
            }
            Divider()
            Text(tr(.helpNote)).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button(tr(.done)) { model.help=false }
                    .controlSize(.large).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:480).id(model.language)
    }
}

// Resolve icons at runtime from the same media families used in Finder.
// Keep these images local to the window process, with SF Symbols as fallback.
private struct MediumIcon:View {
    let kind:MediaIcon
    private static let images: [MediaIcon:NSImage] = {
        let locations:[MediaIcon:String] = [
            .sd:"/System/Library/Extensions/IOSCSIArchitectureModelFamily.kext/Contents/Resources/SD.icns",
            .removable:"/System/Library/Extensions/IOStorageFamily.kext/Contents/Resources/Removable.icns",
            .external:"/System/Library/Extensions/IOStorageFamily.kext/Contents/Resources/External.icns",
            .image:"/System/Library/PrivateFrameworks/DiskImages.framework/Versions/A/Resources/CDiskImage.icns"
        ]
        return locations.compactMapValues {NSImage(byReferencingFile:$0)}
    }()
    var body:some View {
        Group {
            if let native=Self.images[kind], native.isValid {
                Image(nsImage:native).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName:kind.symbol(filled:true)).resizable().scaledToFit()
                    .foregroundStyle(.tint).padding(10)
            }
        }.frame(width:78,height:78).accessibilityHidden(true)
    }
}

// Write access is opt-in, even when it comes from removing a manual exception.
struct ModePicker:View {
    @ObservedObject var model:DashboardModel
    let scope:RuleScope
    let value:MountMode?
    private var pending:RuleChange? {model.changeRequest?.scope == scope ? model.changeRequest : nil}
    private var isDefault:Bool {scope == .all}
    private var label:String {tr(isDefault ? .defaultMode : .thisVolume)}
    private func choose(_ mode:MountMode?) {
        guard mode != value else {return}
        let update=RuleChange(scope:scope,mode:mode)
        if (mode ?? model.policy.standard) == .readWrite && (value ?? model.policy.standard) != .readWrite {
            model.changeRequest=update
        } else {model.changePolicy(update)}
    }
    var body:some View {
        Picker(label,selection:Binding(get:{value},set:choose)) {
            if !isDefault {
                Text(tr(.inheritMode)).tag(MountMode?.none)
                Divider()
            }
            ForEach(MountMode.allCases,id:\.rawValue) { mode in
                Text(mode.title).tag(Optional(mode))
            }
        }.labelsHidden().pickerStyle(.menu).fixedSize()
        .accessibilityLabel(label)
        .alert(tr(isDefault ? .confirmAll : .confirmVolume),
               isPresented:Binding(get:{pending != nil},set:{if !$0 && pending != nil {model.changeRequest=nil}}),presenting:pending) { change in
            Button(tr(.cancel),role:.cancel) {}
            Button(tr(.applyRule)) {model.changePolicy(change)}
        } message: { _ in
            Text(tr(.writeWarning))
        }
    }
}

struct ExceptionsPanel:View {
    @ObservedObject var model:DashboardModel
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(tr(.exceptions)).font(.title2.weight(.semibold))
            Text(tr(.exceptionHint)).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal:false,vertical:true)
            if model.policy.exceptions.isEmpty {
                Text(tr(.emptyRules)).foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity,minHeight:68)
            } else {
                GroupBox {
                    ScrollView {
                        VStack(spacing:0) {
                            ForEach(model.policy.exceptions) { item in
                                HStack(spacing:10) {
                                    Image(systemName:item.icon.symbol(filled:false)).font(.title2)
                                        .foregroundStyle(.tint).frame(width:29)
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(verbatim:item.title).lineLimit(1).truncationMode(.middle)
                                            .fontWeight(.medium).help(item.title)
                                        Text(verbatim:item.detail).font(.caption).foregroundStyle(.secondary)
                                            .monospacedDigit().lineLimit(1)
                                    }
                                    Spacer(minLength:0)
                                    ModePicker(model:model,scope:.saved(item.id),value:item.mode)
                                        .accessibilityLabel(item.title)
                                }.frame(height:60).padding(.horizontal,8)
                                if item.id != model.policy.exceptions.last?.id {Divider().padding(.leading,47)}
                            }
                        }
                    }.frame(height:CGFloat(min(5,model.policy.exceptions.count)*61))
                }
            }
            HStack {
                Spacer()
                Button(tr(.done)) {dismiss()}.controlSize(.large).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:508).background(Color(nsColor:.windowBackgroundColor))
    }
}

final class FormatFields:ObservableObject {
    @Published var format=VolumeFormat.exfat
    @Published var name=""
    @Published var proof=""
}
final class JournalConsent:ObservableObject { @Published var backup=false }
struct JournalSheet:View {
    @ObservedObject var model:DashboardModel
    let disk:Disk
    @StateObject private var consent=JournalConsent()
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Label(tr(.journalRepair),systemImage:"externaldrive.badge.exclamationmark")
                .font(.title2.bold()).fixedSize(horizontal:false,vertical:true)
            Text(verbatim:disk.title).font(.headline).lineLimit(2).truncationMode(.middle)
            Text(verbatim:disk.medium+"   "+disk.id+"   "+amount(disk.size)).foregroundStyle(.secondary)
            Label(tr(.journalWarning),systemImage:"exclamationmark.triangle.fill")
                .foregroundStyle(warningInk).fixedSize(horizontal:false,vertical:true)
            Toggle(isOn:$consent.backup) {
                Text(tr(.journalBackup)).fixedSize(horizontal:false,vertical:true)
            }.toggleStyle(.checkbox)
            HStack {
                Spacer()
                Button(tr(.cancel)) {model.journalTarget=nil}.keyboardShortcut(.cancelAction)
                Button(tr(.journalRepair),role:.destructive) {
                    model.repairJournal(disk,backup:consent.backup)
                    model.journalTarget=nil
                }.disabled(!consent.backup || model.busy || model.refreshing || model.installingUpdate ||
                           model.device?.token != disk.token || model.journalStatus != .journalReady)
            }.controlSize(.large)
        }.padding(22).frame(width:492).background(Color(nsColor:.windowBackgroundColor))
    }
}

struct FormatSheet:View {
    @ObservedObject var model:DashboardModel
    let disk:ExternalDrive
    @StateObject private var fields=FormatFields()
    private var request:FormatRequest {FormatRequest(token:disk.token,proof:fields.proof,name:fields.name,format:fields.format)}
    private var allowed:Bool {
        !model.busy && !model.refreshing && !model.installingUpdate && request.valid(for:disk) &&
        model.external.contains{$0.stamp==disk.stamp && $0.restriction==nil}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            Label(tr(.formatDrive),systemImage:"externaldrive.badge.exclamationmark").font(.title2.bold())
            Text(verbatim:disk.title+"   "+disk.identity).font(.headline).lineLimit(2)
            ForEach(disk.volumes) { v in
                Text(verbatim:v.title+"   "+v.id).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Label(tr(.formatWarning),systemImage:"exclamationmark.triangle.fill")
                .foregroundStyle(warningInk).fixedSize(horizontal:false,vertical:true)
            Divider()
            Picker(tr(.fileSystem),selection:$fields.format) {
                ForEach(VolumeFormat.allCases.filter{$0.supported(disk)},id:\.self) { f in
                    Text(verbatim:f.title).tag(f)
                }
            }
            TextField(tr(.volumeName),text:$fields.name).textFieldStyle(.roundedBorder)
            Text(tr(.formatHint)+"  1–"+String(fields.format.limit)+"   A–Z   a–z   0–9   _   -")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Text(tr(.confirmHint)).fixedSize(horizontal:false,vertical:true)
                Text(verbatim:disk.confirmation).monospaced().fontWeight(.semibold).fixedSize()
            }
            TextField(disk.confirmation,text:$fields.proof).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(tr(.cancel)){model.eraseTarget=nil}.keyboardShortcut(.cancelAction)
                Button(tr(.confirmFormat),role:.destructive) {
                    guard allowed else {return}
                    model.format(disk,request)
                    model.eraseTarget=nil
                    model.listing=false
                }.buttonStyle(.borderedProminent).tint(.red).disabled(!allowed)
            }.controlSize(.large)
        }.padding(24).frame(width:490).background(Color(nsColor:.windowBackgroundColor))
        .onChange(of:fields.format){_,_ in fields.proof=""}
        .onChange(of:fields.name){_,_ in if !fields.proof.isEmpty {fields.proof=""}}
    }
}

struct MediaCard:View {
    @ObservedObject var model:DashboardModel
    let disk:ExternalDrive
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:12) {
                MediumIcon(kind:disk.icon)
                VStack(alignment:.leading,spacing:4) {
                    Text(verbatim:disk.title).font(.title2.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    Text(verbatim:disk.bus+"   "+disk.identity).foregroundStyle(.secondary).font(.callout).monospacedDigit()
                }
                Spacer(minLength:0)
            }
            ForEach(disk.volumes) { v in
                Divider()
                HStack {
                    Text(verbatim:v.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(v.title)
                    Spacer()
                    Text(verbatim:v.id+"   "+amount(v.size)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                if !v.name.isEmpty && !v.kind.isEmpty {Text(verbatim:v.kind).font(.callout).foregroundStyle(.secondary)}
                if let session=model.session,session.id==v.id {
                    Label(tr(model.destination==nil ? .connecting : session.readOnly ? .readonly:.writable),systemImage:"checkmark.circle.fill").foregroundStyle(successInk)
                } else if model.disks.contains(where:{$0.id==v.id}) && !model.busy {
                    Button(tr(.choose)) {model.selected=v.id;model.listing=false}
                } else {
                    let open=v.path.hasPrefix("/Volumes/") && !v.path.contains("/../")
                    HStack(alignment:.firstTextBaseline) {
                        Label(tr(v.status),systemImage:open ? "checkmark.circle.fill":"info.circle")
                            .foregroundStyle(open ? successInk:warningInk).fixedSize(horizontal:false,vertical:true)
                        if open {
                            Spacer(minLength:6)
                            Button(tr(.show)){NSWorkspace.shared.open(URL(fileURLWithPath:v.path,isDirectory:true))}.buttonStyle(.link)
                        }
                    }.font(.callout)
                }
            }
            if let blocked=disk.restriction,blocked != .locked {
                Label(tr(blocked),systemImage:"lock").font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}

struct MediaList:View {
    @ObservedObject var model:DashboardModel
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(tr(.allDrives)).font(.title2.weight(.semibold))
            if model.busy {Text(tr(.activeDrive)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)}
            if model.external.isEmpty {Text(tr(model.mediaError ? .listFailed:.noDrives))}
            ScrollView {
                VStack(spacing:12) {
                    ForEach(model.external) { disk in
                        GroupBox {
                            VStack(alignment:.leading,spacing:12) {
                                MediaCard(model:model,disk:disk)
                                if !model.busy && disk.restriction==nil {
                                    Button(tr(.formatDrive)+"…"){model.eraseTarget=disk}
                                }
                            }.padding(10)
                        }
                    }
                }
            }.frame(height:390)
            HStack {Spacer();Button(tr(.done)){model.listing=false}.keyboardShortcut(.cancelAction)}
        }.padding(20).frame(width:532).background(Color(nsColor:.windowBackgroundColor))
        .sheet(item:$model.eraseTarget){disk in FormatSheet(model:model,disk:disk)}
    }
}

struct Dashboard:View {
    static let width: CGFloat = 548
    @ObservedObject var model: DashboardModel

    private var accessTitle: String {
        tr(model.closing ? .ejecting : model.destination != nil ? (model.session?.readOnly==true ? .readonly : .writable) : model.busy ? .connecting : model.device?.foreign==true ? .unmounted : .readonly)
    }
    @ViewBuilder private var access: some View {
        if model.journalActive {
            if model.journalStatus == .journalChecking {Label(tr(.readonly),systemImage:"lock").foregroundStyle(.secondary)}
        } else if model.closing || (model.busy && model.destination == nil) {
            HStack(spacing:6) { ProgressView().controlSize(.small); Text(accessTitle) }
        } else {
            let writable=model.destination != nil && model.session?.readOnly != true
            Label(accessTitle,systemImage:writable ? "checkmark.circle.fill":(model.device?.foreign==true && !model.busy ? "minus.circle":"lock.fill"))
                .foregroundStyle(writable ? successInk : Color.secondary)
        }
    }
    private var drives: some View {
        VStack(alignment:.leading,spacing:12) {
            if !model.external.isEmpty && (model.device != nil || model.external.count>1 || (model.external.first?.volumes.count ?? 0)>1) {
                HStack {
                    Button {model.listing=true} label:{
                        Label(tr(.allDrives)+" ("+String(model.external.count)+")",systemImage:"externaldrive.connected.to.line.below")
                    }.buttonStyle(.link)
                    Spacer()
                }
            }
            if model.disks.count>1 && !model.busy {
                Picker(tr(.choose),selection:$model.selected) {
                    ForEach(model.disks) { d in Text(d.choice).tag(d.id) }
                }.pickerStyle(.menu)
            }
            if let disk=model.device {
                HStack(alignment:.center,spacing:14) {
                    MediumIcon(kind:disk.mediaIcon)
                    VStack(alignment:.leading,spacing:5) {
                        HStack(alignment:.firstTextBaseline,spacing:10) {
                            Text(disk.title).font(.title.weight(.semibold))
                                .lineLimit(1).truncationMode(.middle).help(disk.title)
                            Spacer(minLength:2)
                            access.font(.callout.weight(.medium)).fixedSize()
                        }
                        HStack(spacing:9) {
                            Text(disk.medium)
                            Divider().frame(height:11)
                            Text(disk.format)
                            Divider().frame(height:11)
                            Text(disk.id).monospacedDigit().textSelection(.enabled)
                        }.font(.callout).foregroundStyle(.secondary)
                        if model.destination != nil && !model.closing {
                            HStack(spacing:5) {
                                Image(systemName:"folder.fill").foregroundStyle(.tint).accessibilityHidden(true)
                                Text(tr(model.destination?.path == Disk.sidebarPath ? .sidebarPath : .path,disk.label)).lineLimit(1).truncationMode(.middle)
                                    .help(tr(model.destination?.path == Disk.sidebarPath ? .sidebarPath : .path,disk.label))
                            }.font(.callout).foregroundStyle(.secondary)
                        } else if model.closing {
                            Text(tr(.saving)).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                if !model.closing, let free = model.freeNow ?? (disk.free >= 0 ? disk.free : nil), disk.size>0 {
                    let used=max(0,disk.size-min(disk.size,max(0,free)))
                    VStack(spacing:6) {
                        ProgressView(value:Double(used),total:Double(disk.size))
                            .progressViewStyle(.linear)
                            .accessibilityLabel(tr(.drive))
                            .accessibilityValue(tr(.capacity,amount(free),amount(disk.size)))
                        HStack {
                            Text(tr(.used,amount(used))).fontWeight(.medium)
                            Spacer(minLength:8)
                            Text(tr(.capacity,amount(free),amount(disk.size))).foregroundStyle(.secondary)
                        }.font(.callout).monospacedDigit()
                    }
                } else if !model.closing {
                    Text(amount(disk.size)).font(.callout).foregroundStyle(.secondary)
                }
                if disk.acceptsRules {
                    Divider()
                    HStack(spacing:8) {
                        VStack(alignment:.leading,spacing:3) {
                            Text(tr(.thisVolume)).fontWeight(.medium)
                            if !disk.canOverride(in:model.disks) || (model.policy.exceptions.contains{$0.id==disk.ruleID} && model.policy.exception(for:disk)==nil) {
                                Text(tr(.noIdentity)).foregroundStyle(.secondary).font(.callout)
                                    .fixedSize(horizontal:false,vertical:true)
                            } else if (model.busy ? model.noPassword : model.approvedTokens.contains(disk.token)) {
                                Label(tr(model.destination==nil ? .recognized:.nopass),systemImage:"checkmark.shield.fill")
                                    .foregroundStyle(successInk).font(.callout).fixedSize(horizontal:false,vertical:true)
                            }
                        }
                        Spacer(minLength:0)
                        if let id=disk.ruleID,disk.canOverride(in:model.disks),
                           !model.policy.exceptions.contains(where:{$0.id==id}) || model.policy.exception(for:disk) != nil {
                            ModePicker(model:model,scope:.selected(disk.token,id),value:model.policy.exception(for:disk)?.mode)
                                .id(disk.token)
                        }
                    }
                }
            } else if let first=model.external.first {
                if first.volumes.count==1 || first.isSlot {
                    MediaCard(model:model,disk:first)
                } else {
                    HStack {
                        MediumIcon(kind:first.icon)
                        VStack(alignment:.leading) {
                            Text(first.title).font(.title2.bold()).lineLimit(1)
                            Text(first.identity).foregroundStyle(.secondary)
                            Button(tr(.allDrives)){model.listing=true}
                        }
                    }
                }
            } else {
                let removed=model.finished && model.ejected
                VStack(spacing:7) {
                    if model.refreshing {
                        ProgressView().controlSize(.regular).padding(.bottom,4)
                    } else {
                        Image(systemName:removed ? "checkmark.circle.fill" : "externaldrive.badge.plus")
                            .font(.system(size:38,weight:.regular)).symbolRenderingMode(.hierarchical)
                            .foregroundStyle(removed ? successInk : Color.accentColor).padding(.bottom,3)
                            .accessibilityHidden(true)
                    }
                    Text(tr(removed ? .safe : model.refreshing ? .searching : model.mediaError ? .listFailed : model.scanIssue.isEmpty ? .noDrives : .unavailable))
                        .font(.title3.weight(.semibold))
                    if !removed {
                        Text(model.scanIssue.isEmpty ? tr(.insert) : model.scanIssue).foregroundStyle(.secondary)
                        if model.scanIssue.isEmpty {
                            Text("NTFS   ext2   ext3   ext4   Btrfs   XFS   ZFS").font(.callout.weight(.medium)).foregroundStyle(.secondary)
                        }
                    }
                }.frame(maxWidth:.infinity,minHeight:125).multilineTextAlignment(.center)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    private func preferenceIcon(_ name:String,_ color:Color)->some View {
        Image(systemName:name).font(.system(size:15,weight:.medium)).foregroundStyle(.white)
            .frame(width:30,height:30).background(color.gradient,in:RoundedRectangle(cornerRadius:7))
            .accessibilityHidden(true)
    }
    private var settings:some View {
        GroupBox {
            VStack(alignment:.leading,spacing:13) {
                HStack(alignment:.top,spacing:11) {
                    preferenceIcon("externaldrive.badge.plus",.blue)
                    VStack(alignment:.leading,spacing:5) {
                        HStack(spacing:8) {
                            Text(tr(.defaultMode)).fontWeight(.medium).fixedSize(horizontal:false,vertical:true)
                            Spacer(minLength:0)
                            ModePicker(model:model,scope:.all,value:model.policy.standard)
                        }
                        HStack(alignment:.firstTextBaseline,spacing:10) {
                            Text(tr(.defaultHint)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                            Spacer(minLength:0)
                            if !model.policy.exceptions.isEmpty {
                                Button(tr(.exceptions)+" (\(model.policy.exceptions.count))") {model.configuring=true}
                                    .buttonStyle(.link).fixedSize()
                            }
                        }.font(.callout)
                    }
                }
                Divider().padding(.leading,41)
                HStack(alignment:.top,spacing:11) {
                    preferenceIcon("power",.indigo)
                    VStack(alignment:.leading,spacing:5) {
                        HStack(spacing:10) {
                            Text(tr(.startup)).fontWeight(.medium).fixedSize(horizontal:false,vertical:true)
                            Spacer(minLength:0)
                            Picker(tr(.startup),selection:Binding(get:{model.loginSelected},set:{ choice in
                                DispatchQueue.main.async {model.changeLogin(choice)}
                            })) {
                                Text(tr(.manualStart)).tag(false)
                                Text(tr(.login)).tag(true)
                            }.labelsHidden().pickerStyle(.segmented).fixedSize()
                        }
                        if let notice=model.loginNotice {
                            Text(tr(notice)).font(.callout).foregroundStyle(warningInk)
                                .fixedSize(horizontal:false,vertical:true)
                            Button(tr(.loginItems)) {SMAppService.openSystemSettingsLoginItems()}
                        } else {
                            Text(tr(model.loginSelected ? .background:.manualHint))
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                }
            }.padding(9)
        } label: {
            Text(tr(.settings)).font(.headline)
        }
    }
    private var guidance: some View {
        VStack(alignment:.leading,spacing:9) {
            if let state=model.journalStatus {
                Label(tr(state),systemImage:model.journalActive ? "hourglass":"checkmark.circle.fill")
                    .foregroundStyle(model.journalActive ? Color.secondary:successInk)
            } else if model.formatting {
                Label(tr(.formatting),systemImage:"hourglass").foregroundStyle(.secondary)
            } else if model.formatted && model.error.isEmpty && !model.busy {
                Label(tr(.formatDone),systemImage:"checkmark.circle.fill").foregroundStyle(successInk)
            } else if !model.error.isEmpty {
                Label(model.error,systemImage:"exclamationmark.triangle.fill").foregroundStyle(warningInk)
            } else if model.device==nil && model.external.first?.isSlot == true {
                EmptyView()
            } else if model.device==nil && !model.external.isEmpty {
                Label(tr(.readySystem),systemImage:"info.circle").foregroundStyle(.secondary)
            } else if model.finished {
                Label(tr(model.ejected ? .nextInsert : model.detached ? .detached : .readAgain),systemImage:"checkmark.circle.fill").foregroundStyle(successInk)
            } else if model.busy && model.destination == nil && !model.closing {
                Label(tr(model.device?.foreign==true ? .connecting:.preparing),systemImage:"info.circle").foregroundStyle(.secondary)
            } else if model.busy {
                Label(tr(model.closing ? .wait : (model.destination?.path == Disk.sidebarPath ? .sidebarHint : (model.device?.isSD==true ? .ejectHint : .driveHint))),systemImage:"info.circle").foregroundStyle(.secondary)
            } else if model.device?.hasWriteAccess==false {
                Label(tr(.locked),systemImage:"lock").foregroundStyle(.secondary)
            } else if model.device?.foreign==true {
                Label(tr(.linuxHint),systemImage:"info.circle").foregroundStyle(.secondary)
            } else {
                Label(tr(.idle),systemImage:"info.circle").foregroundStyle(.secondary)
            }
            if let disk=model.device,disk.canCheckJournal,!model.busy {
                if model.journalStatus == .journalReady {
                    Button {model.journalTarget=disk} label:{
                        Label(tr(.journalRepair)+"…",systemImage:"wrench.and.screwdriver")
                    }.disabled(model.refreshing)
                } else if model.journalStatus == nil {
                    Button {model.checkJournal(disk)} label:{
                        Label(tr(.journalCheck)+"…",systemImage:"doc.text.magnifyingglass")
                    }.buttonStyle(.link).disabled(model.refreshing)
                }
            }
        }.font(.callout).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
    }
    private var buttons: some View {
        HStack(spacing:9) {
            if model.formatting || model.journalActive {
                ProgressView().controlSize(.small)
            } else if model.device==nil,let d=model.external.first {
                if d.restriction==nil {
                    Button(tr(.formatDrive)+"…"){model.eraseTarget=d}
                        .disabled(model.refreshing)
                }
                if !d.isSlot {
                    Button(FileManager.default.displayName(atPath:"/System/Applications/Utilities/Disk Utility.app")) {NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/Utilities/Disk Utility.app"))}
                }
            } else if model.destination != nil {
                Button {model.stop()} label:{Label(tr(.eject),systemImage:"eject")}.disabled(model.closing)
                Button(tr(.show)) { model.showFolder() }.buttonStyle(.borderedProminent)
                    .disabled(model.closing).keyboardShortcut(.defaultAction)
            } else if model.busy {
                ProgressView().controlSize(.small)
                Text(tr(.connecting))
            } else if let d=model.device,d.foreign {
                if model.approvedTokens.contains(d.token) {
                    Menu {
                        Button(tr(.readonly)) {model.start(d,prompt:true,readOnly:true)}
                        Button(tr(.writable)) {model.promptOnly=true;model.confirmation=d}.disabled(!d.hasWriteAccess)
                    } label: {Image(systemName:"lock.open")}
                    .menuStyle(.borderlessButton).fixedSize().help(tr(.manualTip))
                    .accessibilityLabel(tr(.manualButton)).disabled(model.refreshing)
                }
                Button(tr(.readonly)) {model.start(d,prompt:false,readOnly:true)}
                    .buttonStyle(.borderedProminent).disabled(model.refreshing)
                Button(tr(.writable)) {model.promptOnly=false;model.confirmation=d}
                    .disabled(model.refreshing || !d.hasWriteAccess)
            } else if let d=model.device {
                if model.approvedTokens.contains(d.token) {
                    Button(tr(.manualButton)) {model.promptOnly=true; model.confirmation=d}
                        .disabled(model.refreshing).help(tr(.manualTip))
                }
                Button(tr(.enable)) {model.promptOnly=false; model.confirmation=d}
                    .buttonStyle(.borderedProminent).disabled(!d.hasWriteAccess || model.refreshing)
            }
        }.controlSize(.large).fixedSize()
    }
    private var version:some View {
        Button {model.checkRelease()} label: {
            HStack(spacing:4) {
                Text(verbatim:appVersion)
                Image(systemName:model.newVersion == nil ? "arrow.triangle.2.circlepath" : "arrow.down.circle.fill")
            }
        }.buttonStyle(.plain).font(.caption)
        .foregroundStyle(model.newVersion == nil ? Color.secondary:Color.accentColor)
        .help(model.newVersion.map{tr(.updateAvailable,$0)} ?? tr(model.checkingRelease ? .updateChecking:.checkUpdates))
        .accessibilityLabel(tr(.checkUpdates)+" "+appVersion)
        .disabled(model.installingUpdate).fixedSize()
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:18) {
                drives
                settings
                guidance
            }.padding(.horizontal,22).padding(.top,15).padding(.bottom,18)
            Divider()
            ViewThatFits(in:.horizontal) {
                HStack {version; Spacer(minLength:12); buttons}
                VStack(alignment:.trailing,spacing:8) {buttons; version}.frame(maxWidth:.infinity,alignment:.trailing)
            }.padding(.horizontal,22).padding(.vertical,15)
        }
        .frame(width:Self.width)
        .background(Color(nsColor:.windowBackgroundColor))
        .disabled(model.installingUpdate || model.formatting || model.journalActive)
        .id(model.language)
        .sheet(item:$model.journalTarget) {disk in JournalSheet(model:model,disk:disk)}
        .sheet(isPresented:$model.listing) {MediaList(model:model)}
        .sheet(item:Binding(get:{model.listing ? nil:model.eraseTarget},set:{if !model.listing {model.eraseTarget=$0}})) {disk in
            FormatSheet(model:model,disk:disk)
        }
        .sheet(isPresented:$model.configuring) { ExceptionsPanel(model:model) }
        .alert(tr(.enableTitle,model.confirmation?.title ?? ""),isPresented:Binding(get:{model.confirmation != nil},set:{if !$0 {model.confirmation=nil}}),presenting:model.confirmation) { disk in
            Button(tr(.cancel),role:.cancel) { }
            Button(tr(.connect)) { model.start(disk,prompt:model.promptOnly) }
        } message: { disk in
            Text(verbatim:"\(disk.medium)  \(amount(disk.size))  \(disk.id)\n\n"+tr(disk.foreign ? .linuxDetail:.enableDetail))
        }
        .sheet(isPresented:$model.help) { HelpPanel(model:model) }
    }
}
#endif
#if !BRIDGE_IMAGE_TEST && !BRIDGE_UI_TEST && !BRIDGE_PANEL
@main struct MountPoint {
    @MainActor static func main() {
        let args=CommandLine.arguments
        do {
            switch args.dropFirst().first {
            case "--request-event-folder":
                NSApplication.shared.setActivationPolicy(.accessory)
                try Setup.folder()
                print("FSKit socket OK");return
            case "--check-fskit":
                let module=try Disk.verifiedModule()
                guard Disk.extensionEnabled(module) else {throw Failure(.setupExtension)}
                try Disk.checkEventAccess()
                print("FSKit socket OK")
                return
            case "--remember-sd":
                guard args.count==4,let guid=UUID(uuidString:args[2]),let bytes=Int64(args[3]), bytes>0 else { exit(64) }
                let store=MountRules.load()
                var next=store.policy
                next.set(MountRules.enrolled(guid,bytes,.readWrite))
                _=try store.updating(next)
                guard UserDefaults.standard.synchronize() else { exit(1) }
                print("SD profile saved"); return
            case "--sd-register", "--sd-unregister", "--sd-status":
                if args[1]=="--sd-register" {try Setup.register()}
                if args[1]=="--sd-unregister" {try Setup.unregister()}
                print("sd status = \(Setup.daemon.status.rawValue)");return
            case "--login-on","--login-off":
                try Login.system.set(args[1]=="--login-on")
                print("login status = \(Login.system.read().rawValue)"); return
            case "--inventory":
                let encoder=JSONEncoder()
                encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
                print(String(decoding:try encoder.encode(Inventory.display(Inventory.scan(),pending:Inventory.cardInReader() == true)),as:UTF8.self))
                return
            case "--inspect":
                let rule=MountRules.load()
                let disks=try Disk.scan()
                for item in disks {
                    print("device=\(item.id) title=\(item.title) bus=\(item.bus) size=\(item.size) physical=\(item.physical) removable=\(item.removable) profileMatch=\(rule.policy.exception(for:item) != nil) autoEligible=\(rule.eligible(disks)==item)")
                }
                print("visible=\(disks.count)")
                return
            case "--status":
                print("service = \((try? run(engine.path, ["--service-status"])) != nil)")
                let guest=engine.deletingLastPathComponent().appendingPathComponent("LinuxVolume")
                print("guest service = \((try? run(guest.path,["--service-status"])) != nil)")
                let rule=MountRules.load()
                print("login = \(Login.system.read().rawValue), default = \(rule.policy.standard.rawValue), exceptions = \(rule.policy.exceptions.count)")
                return
            default: break
            }
        } catch {
            fputs("\(error as NSError)\n",stderr); exit(1)
        }
        let app=NSApplication.shared, delegate=Delegate()
        app.setActivationPolicy(.accessory)
        app.delegate=delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
