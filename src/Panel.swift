// SPDX-License-Identifier: GPL-2.0-or-later
// All drive, login and preference changes belong to the menu-bar process.
// A short-lived accessory owns SwiftUI's view hierarchy and rendering caches.
#if !BRIDGE_IMAGE_TEST || BRIDGE_WINDOW_TEST
import AppKit
import Foundation
import Darwin
import ServiceManagement
#if BRIDGE_PANEL
import SwiftUI
#endif

struct PanelState: Codable {
    let external:[ExternalDrive]
    let mediaError:Bool,formatting:Bool,formatted:Bool
    let journalStatus:Phrase?
    var journalActive:Bool {journalStatus == .journalChecking || journalStatus == .journalWorking}
    let disks: [Disk]
    let selected: String
    let refreshing: Bool
    let session: Disk?
    let destination: URL?
    let closing: Bool
    let ejected: Bool
    let finished: Bool
    let detached: Bool
    let policy: MountPolicy
    let installingUpdate: Bool
    let checkingRelease: Bool
    let newVersion: String?
    let loginSelected: Bool
    let loginNotice: Phrase?
    let approvedTokens: Set<String>
    let noPassword: Bool
    let freeNow: Int64?
    let language: Language
    let error: String
    let scanIssue: String
    var busy: Bool { session != nil || formatting || journalActive }
    var device: Disk? { session ?? disks.first { $0.id == selected } }
}

private enum Presentation: Codable {
    case update(PanelState)
    case show(PanelState, NSPoint?)
    case notice(PanelState, String)
}
private enum Action: Codable {
    case journalCheck(String),journalRepair(String,Bool)
    case format(ExternalDrive,FormatRequest)
    case checkRelease
    case select(String,String), language(Language), refresh
    case login(Bool), policy(RuleChange)
    case connect(String, Bool, Bool), eject(String), reveal(String)
    case visible(Bool), active, dialog(Bool), closed(NSPoint?)
}

// One anonymous full-duplex socket per window process. No listening socket,
// named files or shared defaults. A slow or blocked view never blocks the main
// queue. EOF releases the opposite end even if one process exits unexpectedly.
private final class Channel: @unchecked Sendable {
    private let fd: Int32
    private let writer = DispatchQueue(label:"local.mountpoint.panel.send")
    private static let maxSize = 1024 * 1024
    init(_ fd: Int32) {
        self.fd = fd
        var one: Int32 = 1
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&one,socklen_t(MemoryLayout.size(ofValue:one)))
        var timeout = timeval(tv_sec:5,tv_usec:0)
        setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,socklen_t(MemoryLayout.size(ofValue:timeout)))
    }
    deinit { Darwin.close(fd) }
    func send<T: Encodable>(_ message:T) {
        writer.async { [self] in
            guard var data = try? JSONEncoder().encode(message), data.count < Self.maxSize else {
                disconnect(); return
            }
            data.append(10)
            data.withUnsafeBytes { bytes in
                var i = 0
                while i < bytes.count {
                    let n = Darwin.write(fd, bytes.baseAddress!.advanced(by:i), bytes.count-i)
                    if n < 0 && errno == EINTR { continue }
                    guard n > 0 else { disconnect(); return }
                    i += n
                }
            }
        }
    }
    func finish(_ completion: @escaping () -> Void) {
        writer.async { [self] in
            shutdown(fd,SHUT_WR)
            DispatchQueue.main.async { completion() }
        }
    }
    func disconnect() { shutdown(fd,SHUT_RDWR) }
    func read<T: Decodable>(_ type:T.Type, receive:@escaping (T)->Void, eof:@escaping ()->Void) {
        DispatchQueue.global(qos:.userInitiated).async { [self] in
            defer { DispatchQueue.main.async { eof() } }
            var buffer = [UInt8](repeating:0,count:8192)
            var pending = Data()
            let decoder = JSONDecoder()
            while true {
                let n = Darwin.read(fd,&buffer,buffer.count)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return }
                pending.append(contentsOf:buffer.prefix(n))
                while let end = pending.firstIndex(of:10) {
                    guard end - pending.startIndex < Self.maxSize,
                          let item = try? decoder.decode(T.self,from:pending[..<end]) else {return}
                    pending.removeSubrange(...end)
                    DispatchQueue.main.async {receive(item)}
                }
                if pending.count >= Self.maxSize {return}
            }
        }
    }
}

#if !BRIDGE_PANEL
#if BRIDGE_UI_TEST
typealias DashboardModel = Session
#endif
extension PanelState {
    init(_ s:Session) {
        self.init(external:s.external,mediaError:s.mediaError,formatting:s.formatting,formatted:s.formatted,journalStatus:s.journalStatus,disks:s.disks, selected:s.selected, refreshing:s.refreshing,
                  session:s.session, destination:s.destination, closing:s.closing,
                  ejected:s.ejected, finished:s.finished, detached:s.detached, policy:s.policy,
                  installingUpdate:s.installingUpdate, checkingRelease:s.checkingRelease, newVersion:s.newVersion,
                  loginSelected:s.loginSelected, loginNotice:s.loginNotice,
                  approvedTokens:s.approvedTokens, noPassword:s.noPassword, freeNow:s.freeNow,
                  language:s.language, error:s.error, scanIssue:s.scanIssue)
    }
}
final class PanelHost {
    private let model: Session
    private var channel: Channel?
    private var process: Process?
    private var origin: NSPoint?
    init(model:Session) { self.model=model }
    deinit { channel?.disconnect() }

    func update() {
        guard let channel else { return }
        channel.send(Presentation.update(PanelState(model)))
    }
    func present() { open(.show(PanelState(model),origin)) }
    func notice(_ name:String) { open(.notice(PanelState(model),name)) }

    private func open(_ message:Presentation) {
        do {
            if let peer=channel, !((process?.isRunning) ?? false) { release(peer) }
            if channel == nil { try launch() }
            channel?.send(message)
        } catch {
            let alert=NSAlert(error:error)
            alert.runModal()
        }
    }
    private func release(_ peer:Channel) {
        guard channel === peer else {return}
        channel=nil
        process=nil
        peer.disconnect()
        model.dialogChanged(false)
        model.setVisible(false)
    }
    private func launch() throws {
        let helper=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/MountPointWindow.app/Contents/MacOS/MountPointWindow")
        var pair=[Int32](repeating:-1,count:2)
        guard socketpair(AF_UNIX,SOCK_STREAM,0,&pair)==0 else {
            throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno))
        }
        let peer=Channel(pair[0])
        let input=FileHandle(fileDescriptor:pair[1],closeOnDealloc:true)
        defer {try? input.close()}
        guard fcntl(pair[0],F_SETFD,FD_CLOEXEC)==0, fcntl(pair[1],F_SETFD,FD_CLOEXEC)==0 else {
            throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno))
        }
        let task=Process()
        task.executableURL=helper
        task.arguments=["--panel"]
        task.standardInput=input
        task.standardOutput=FileHandle.nullDevice
        try task.run()
        process=task
        channel=peer
        peer.read(Action.self,receive:{ [weak self,weak peer] action in
            guard let self,let peer,self.channel === peer else {return}
            self.act(action,from:peer)
        },eof:{ [weak self,weak peer] in
            if let peer {self?.release(peer)}
        })
    }
    private func act(_ action:Action,from peer:Channel) {
        let m=model
        // Tokens identify the insertion, not just the reusable BSD device name.
        switch action {
        case .journalCheck(let token):
            if let disk=m.device,disk.token==token {m.checkJournal(disk)}
        case .journalRepair(let token,let backup):
            if let disk=m.device,disk.token==token {m.repairJournal(disk,backup:backup)}
        case .format(let disk,let request):
            guard m.remoteDialog,!m.busy,let selected=m.external.first(where:{$0.stamp==disk.stamp}) else {
                m.issue=Failure(.changed);return
            }
            m.format(selected,request)
        case .checkRelease: m.checkRelease()
        case .active: m.refreshLogin()
        case .visible(let value): m.setVisible(value)
        case .dialog(let value): m.dialogChanged(value)
        case .closed(let point):
            if let point {origin=point}
            release(peer)
        case .refresh: if m.busy {m.checkSpace();m.updateMedia(delay:0)} else {m.refreshButton()}
        case .login(let value): m.changeLogin(value)
        case .policy(let change): m.changePolicy(change)
        case .language(let value): m.language=value
        case .select(let id,let token):
            if !m.busy && m.disks.contains(where:{$0.id==id && $0.token==token}) {m.selected=id}
        case .connect(let token,let prompt,let readOnly):
            if let d=m.device,!m.busy,d.token==token {m.start(d,prompt:prompt,readOnly:readOnly)}
        case .eject(let token):
            if m.session?.token==token {m.stop()}
        case .reveal(let token):
            if m.session?.token==token {m.showFolder()}
        }
    }
}
#else
@dynamicMemberLookup
final class DashboardModel: ObservableObject {
    @Published private(set) var state: PanelState
    @Published var help=false
    @Published var promptOnly=false
    @Published var listing=false
    @Published var journalTarget:Disk? {didSet {dialogChanged()}}
    func checkJournal(_ disk:Disk){send(.journalCheck(disk.token))}
    func repairJournal(_ disk:Disk,backup:Bool){send(.journalRepair(disk.token,backup))}
    @Published var eraseTarget:ExternalDrive? {didSet {dialogChanged()}}
    func format(_ drive:ExternalDrive,_ request:FormatRequest){send(.format(drive,request))}
    @Published var configuring=false { didSet {dialogChanged()} }
    @Published var changeRequest:RuleChange? { didSet {dialogChanged()} }
    @Published var confirmation:Disk? { didSet {dialogChanged()} }
    private let send:(Action)->Void
    fileprivate init(_ snapshot:PanelState,send:@escaping (Action)->Void) {
        state=snapshot
        self.send=send
    }
    subscript<T>(dynamicMember key:KeyPath<PanelState,T>)->T {state[keyPath:key]}
    func apply(_ snapshot:PanelState) {
        state=snapshot
        if let target=journalTarget,target.token != state.device?.token || state.journalStatus != .journalReady {journalTarget=nil}
        if let target=eraseTarget,!state.external.contains(where:{$0.stamp==target.stamp}) {eraseTarget=nil}
        if let confirmation, confirmation.token != state.device?.token { self.confirmation=nil }
        if case let .selected(token,_) = changeRequest?.scope, token != state.device?.token {changeRequest=nil}
    }
    private func dialogChanged() {send(.dialog(confirmation != nil || configuring || changeRequest != nil || journalTarget != nil || eraseTarget != nil))}
    var selected:String {
        get {state.selected}
        set {if let d=state.disks.first(where:{$0.id==newValue}) {send(.select(newValue,d.token))}}
    }
    var language:Language {
        get {state.language}
        set {send(.language(newValue))}
    }
    func checkRelease() {send(.checkRelease)}
    func refreshButton() {send(.refresh)}
    func changeLogin(_ value:Bool) {send(.login(value))}
    func changePolicy(_ change:RuleChange) {send(.policy(change))}
    func start(_ d:Disk,prompt:Bool,readOnly:Bool=false) {send(.connect(d.token,prompt,readOnly))}
    func stop() {if let d=state.session {send(.eject(d.token))}}
    func showFolder() {if let d=state.session {send(.reveal(d.token))}}
    func setVisible(_ value:Bool) {send(.visible(value))}
}

private final class WindowDelegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    private let channel=Channel(STDIN_FILENO)
    private var model:DashboardModel!
    private var window:BridgeWindow?
    private var previousOrigin:NSPoint?
    private var closing=false

    func applicationDidFinishLaunching(_ notification:Notification) {
        channel.read(Presentation.self, receive:{[weak self] in self?.receive($0)},
                     eof:{NSApp.terminate(nil)})
    }
    func applicationDidBecomeActive(_ notification:Notification) { channel.send(Action.active) }
    private func receive(_ message:Presentation) {
        guard !closing else {return}
        let state:PanelState
        switch message {
        case .update(let s),.show(let s,_),.notice(let s,_):state=s
        }
        Language.windowSelection=state.language
        if let model {model.apply(state)}
        else {model=DashboardModel(state){ [weak self] in self?.channel.send($0) }}
        switch message {
        case .show(_,let point):
            previousOrigin=point
            let panel=window ?? makeWindow()
            window=panel
            NSApp.activate(ignoringOtherApps:true)
            if panel.isMiniaturized {panel.deminiaturize(nil)}
            panel.makeKeyAndOrderFront(nil)
            model.setVisible(panel.occlusionState.contains(.visible))
        case .notice(_,let name):showEjected(name)
        case .update:
            if state.busy,let toast {
                toast.orderOut(nil)
                self.toast=nil
                DispatchQueue.main.async { [weak self] in self?.finishIfHidden() }
            }
        }
        window?.updateToolbar()
        DispatchQueue.main.async { [weak self] in self?.resize() }
    }
    private func finishIfHidden() {
        guard window==nil,toast==nil,!closing else {return}
        closing=true
        channel.send(Action.closed(previousOrigin))
        channel.finish {NSApp.terminate(nil)}
    }
    private var toast:NSPanel?
    func showEjected(_ name:String) {
        toast?.orderOut(nil)
        let view=NSHostingView(rootView:SafeNotice(name:name))
        let size=view.fittingSize
        let panel=NSPanel(contentRect:NSRect(origin:.zero,size:size),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.contentView=view; panel.backgroundColor = .clear; panel.isOpaque=false
        panel.hasShadow=true; panel.level = .floating; panel.ignoresMouseEvents=true
        panel.hidesOnDeactivate=false; panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        if let frame=NSScreen.main?.visibleFrame {panel.setFrameTopLeftPoint(NSPoint(x:frame.maxX-size.width-18,y:frame.maxY-16))}
        toast=panel
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline:.now()+4) { [weak self,weak panel] in
            panel?.orderOut(nil)
            if self?.toast === panel {self?.toast=nil; self?.finishIfHidden()}
        }
    }
    private func makeWindow() -> BridgeWindow {
        let window = BridgeWindow(model:model)
        if let previousOrigin {
            window.setFrameTopLeftPoint(previousOrigin)
            window.setFrame(window.constrainFrameRect(window.frame,to:window.screen),display:false)
        } else {window.center()}
        window.delegate=self
        return window
    }
    func windowWillClose(_ notification:Notification) {
        guard let window, notification.object as? NSWindow === window else {return}
        previousOrigin=NSPoint(x:window.frame.minX,y:window.frame.maxY)
        model.setVisible(false)
        window.delegate=nil
        self.window=nil
        finishIfHidden()
    }
    func windowDidChangeOcclusionState(_ notification:Notification) {
        guard let window, notification.object as? NSWindow === window else {return}
        let visible=window.occlusionState.contains(.visible) && !window.isMiniaturized
        model.setVisible(visible)
        if visible {resize()}
    }
    private func resize() {
        guard let window,window.occlusionState.contains(.visible) else {return}
        let size=window.contentView?.fittingSize ?? .zero
        if size.width>0 && size.height>0 && window.contentLayoutRect.size != size {
            let top = window.frame.maxY
            var f=window.frameRect(forContentRect:NSRect(origin:.zero,size:size))
            f.origin=NSPoint(x:window.frame.minX,y:top-f.height)
            if let visible = window.screen?.visibleFrame {
                f.origin.y = min(max(visible.minY,f.origin.y),visible.maxY-f.height)
            }
            window.setFrame(f,display:true)
        }
    }
}
@main struct PanelMain {
    @MainActor static func main() {
        var kind:Int32=0
        var length=socklen_t(MemoryLayout.size(ofValue:kind))
        guard CommandLine.arguments.dropFirst().first=="--panel",
              getsockopt(STDIN_FILENO,SOL_SOCKET,SO_TYPE,&kind,&length)==0,
              kind==SOCK_STREAM else {return}
        let app=NSApplication.shared, delegate=WindowDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate=delegate
        withExtendedLifetime(delegate) {app.run()}
    }
}
#endif
#endif
