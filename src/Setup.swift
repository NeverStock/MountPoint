// SPDX-License-Identifier: GPL-2.0-or-later
#if !BRIDGE_PANEL && (!BRIDGE_IMAGE_TEST || BRIDGE_WINDOW_TEST)
import AppKit
import ServiceManagement

enum Setup {
    // Keep the 1.2 preference for accounts that already finished setup.
    static let marker = "SetupCompleted120"
    static let file = "local.mountpoint.sdaccess.v122.plist"
    static let path = "/Library/PrivilegedHelperTools/local.mountpoint.sdaccess"
    static var daemon: SMAppService { .daemon(plistName: file) }

    // Launch only the signed FUSE-T companion matching the supported FSKit
    // protocol. Only FUSE-T itself can initialize its macOS app group.
    static let hostID = "org.fuset.fskit-srv"
    static let hostRule = #"anchor apple generic and identifier "org.fuset.fskit-srv" and certificate leaf[subject.OU] = "6DY7Z4SVDZ" and (cdhash H"109dfd67025799c8cdef0a48cc44116b6acda90c" or cdhash H"db50cbcfdabc6b7a4df29bf8ada8d460c1ced167")"#
    static var container: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/6DY7Z4SVDZ.org.fuset.fskit-srv",isDirectory:true)
    }
    static var directory: URL {container.appendingPathComponent("s",isDirectory:true)}

    enum DirectoryState: Equatable { case missing, present, inaccessible, unsafe }
    static func state(_ url:URL) -> DirectoryState {
        var info=stat()
        if lstat(url.path,&info) != 0 {
            switch errno {
            case ENOENT: return .missing
            case EPERM,EACCES: return .inaccessible
            default: return .unsafe
            }
        }
        guard (info.st_mode & S_IFMT)==S_IFDIR,info.st_uid==getuid(),
              url.resolvingSymlinksInPath().path==url.path else {return .unsafe}
        return .present
    }
    static func hostURL(_ module:String) -> URL? {
        guard module==Disk.systemExtension else {return nil}
        return URL(fileURLWithPath:"/Applications/fuse-t.app",isDirectory:true)
    }
    static func verifyHost(_ url:URL) -> Bool {
        var st=stat()
        guard url.path=="/Applications/fuse-t.app",lstat(url.path,&st)==0,
              st.st_uid==0,(st.st_mode & S_IFMT)==S_IFDIR,(st.st_mode & 0o022)==0,
              url.resolvingSymlinksInPath().path==url.path else {return false}
        return (try? run("/usr/bin/codesign",["--verify","--strict","--deep","-R="+hostRule,url.path])) != nil
    }
    static func needsLaunch(_ state:DirectoryState, running:Bool) -> Bool {
        state == .missing && !running
    }

    @MainActor static func prepareContainer(_ module:String) async -> Bool {
        let initial=state(container)
        if initial != .missing {return initial != .unsafe}
        guard let host=hostURL(module) else {return false}
        let running=NSRunningApplication.runningApplications(withBundleIdentifier:hostID)
            .contains { $0.bundleURL?.path==host.path && !$0.isTerminated }
        var owned:NSRunningApplication?
        if needsLaunch(initial,running:running) {
            guard await Task.detached(priority:.userInitiated,operation:{ verifyHost(host) }).value else {return false}
            if state(container) == .present {return true}
            // Recheck after the asynchronous signature check. The user may
            // have opened FUSE-T in the meantime.
            let prior=NSRunningApplication.runningApplications(withBundleIdentifier:hostID)
                .filter { !$0.isTerminated }
            if !prior.isEmpty {return await waitForContainer(nil)}
            let options=NSWorkspace.OpenConfiguration()
            options.activates=false
            options.hides=true
            options.addsToRecentItems=false
            options.createsNewApplicationInstance=true
            options.allowsRunningApplicationSubstitution=false
            guard let app=try? await NSWorkspace.shared.openApplication(at:host,configuration:options),
                  app.bundleIdentifier==hostID,app.bundleURL?.path==host.path else {return false}
            owned=app
        }
        let ready=await waitForContainer(owned)
        // The companion can show a window late in its launch cycle. Give
        // AppKit time to process a normal quit before presenting modal UI.
        // During a cold launch the first AppKit quit can be ignored. Limit
        // the fallback to this exact newly spawned control panel. Never
        // signal a pre-existing app, an extension, or a process by name.
        if let app=owned,!app.isTerminated {
            let pid=app.processIdentifier
            _=app.hide()
            _=app.terminate()
            for _ in 0..<12 {
                if app.isTerminated {break}
                try? await Task.sleep(nanoseconds:100_000_000)
            }
            if pid>1,!app.isTerminated,
               let current=NSRunningApplication(processIdentifier:pid),current==app,
               current.bundleIdentifier==hostID,current.bundleURL?.path==host.path,
               current.executableURL?.path==host.appendingPathComponent("Contents/MacOS/fuse-t").path {
                _=Darwin.kill(pid,SIGTERM)
            }
        }
        return ready
    }

    @MainActor static func waitForContainer(_ owned:NSRunningApplication?) async -> Bool {
        // A short, bounded wait only during interactive setup. No background polling.
        for _ in 0..<40 {
            if Task.isCancelled {return false}
            switch state(container) {
            case .present,.inaccessible:
                if owned?.isFinishedLaunching != false {return true}
            case .unsafe: return false
            case .missing: break
            }
            try? await Task.sleep(nanoseconds:125_000_000)
        }
        return state(container) == .present
    }

    // Pure decision logic for first launch, repairs and offline UI tests.
    enum Step: Equatable { case install, bootstrapFailure, extensionSettings, createFolder, folder, register, approve, verify, finished, offline }
    static func step(module:Bool, enabled:Bool, socket:Bool, installed:Bool,
                     status:SMAppService.Status, reachable:Bool?, socketFolder:DirectoryState = .present) -> Step {
        if !module { return .install }
        if !enabled { return .extensionSettings }
        if !socket {
            switch socketFolder {
            case .missing: return .createFolder
            case .present,.inaccessible: return .folder
            case .unsafe: return .bootstrapFailure
            }
        }
        if !installed { return .install }
        switch status {
        case .notFound,.notRegistered: return .register
        case .requiresApproval: return .approve
        case .enabled:
            guard let ok=reachable else {return .verify}
            return ok ? .finished : .offline
        @unknown default: return .offline
        }
    }
    static func installed() -> Bool {
        var s=stat()
        return lstat(path,&s)==0 && (s.st_mode & S_IFMT)==S_IFREG && s.st_uid==0 && s.st_gid==0 &&
            s.st_nlink==1 && (s.st_mode & 0o7777)==0o755 &&
            !FileManager.default.fileExists(atPath:"/Library/LaunchDaemons/"+file)
    }
    static func register() throws {
        guard installed(), getuid()==geteuid(), getuid()>=501,
              Bundle.main.bundleURL.path=="/Applications/MountPoint.app",
              Bundle.main.bundleIdentifier=="local.mountpoint.mac" else { throw Failure(.setupNeedsInstall) }
        let service=daemon
        if service.status == .notRegistered || service.status == .notFound {
            do { try service.register() }
            catch { if service.status != .requiresApproval {throw error} }
        }
    }
    static func unregister() throws {
        let service=daemon
        if service.status == .enabled || service.status == .requiresApproval {try service.unregister()}
    }
    // macOS can allow the host to make its container but deny mkdir from
    // the GUI client. Request only the exact new socket path from the user.
    static func matchesDirectory(_ url:URL) -> Bool {
        url.isFileURL && url.standardizedFileURL.path==directory.path &&
            url.resolvingSymlinksInPath().path==directory.path
    }
    @MainActor static func createFolder() throws -> Bool {
        guard state(container) == .present,state(directory) == .missing else {throw Failure(.setupBootstrap)}
        let panel=NSSavePanel()
        panel.title="MountPoint"
        panel.message=tr(.setupCreateFolder)
        panel.prompt=tr(.setupCreate)
        panel.nameFieldLabel=tr(.setupFolderName)
        panel.showsTagField=false
        panel.nameFieldStringValue="s"
        panel.canCreateDirectories=false
        panel.directoryURL=container
        NSApp.activate(ignoringOtherApps:true)
        guard panel.runModal() == .OK else {return false}
        guard let url=panel.url,matchesDirectory(url),state(container) == .present,
              state(directory) == .missing else {throw Failure(.setupBootstrap)}
        let scoped=url.startAccessingSecurityScopedResource()
        defer {if scoped {url.stopAccessingSecurityScopedResource()}}
        guard mkdir(directory.path,0o700)==0,state(directory) == .present else {throw Failure(.setupBootstrap)}
        return true
    }
    @MainActor static func folder() throws {
        let panel=NSOpenPanel()
        let current=state(directory)
        guard current == .present || current == .inaccessible else {throw Failure(.setupBootstrap)}
        panel.title="MountPoint"
        panel.message=tr(.eventFolder)
        panel.canChooseDirectories=true
        panel.canChooseFiles=false
        panel.allowsMultipleSelection=false
        panel.canCreateDirectories=false
        panel.directoryURL=directory
        NSApp.activate(ignoringOtherApps:true)
        guard panel.runModal() == .OK,let url=panel.url,matchesDirectory(url) else {throw Failure(.eventAccess)}
        let scoped=url.startAccessingSecurityScopedResource()
        defer {if scoped {url.stopAccessingSecurityScopedResource()}}
        try Disk.checkEventAccess()
    }

    static func clientsReady() -> Bool {
        let guest=engine.deletingLastPathComponent().appendingPathComponent("LinuxVolume")
        return [engine,guest].allSatisfy { (try? run($0.path,["--service-status"])) != nil }
    }

    @MainActor static func prompt(_ message:Phrase,_ buttons:Phrase...) -> Int {
        let alert=NSAlert()
        alert.messageText=tr(.setupTitle)
        alert.informativeText=tr(message)
        for key in buttons {alert.addButton(withTitle:tr(key))}
        if buttons.count>1 {((buttons.first == .cancel) ? alert.buttons.first : alert.buttons.last)?.keyEquivalent="\u{1b}"}
        NSApp.activate(ignoringOtherApps:true)
        return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }
}

@MainActor extension Delegate {
    @objc func configure() {
        guard !settingUp,!model.busy else {return}
        settingUp=true
        model.remoteDialog=true
        checkSetup()
    }
    private func endSetup(remember:Bool=false) {
        if remember {UserDefaults.standard.set(true,forKey:Setup.marker)}
        settingUp=false
        model.remoteDialog=false
        model.listen()
        scheduleReleaseCheck()
        show()
    }
    private func checkSetup() {
        // Security checks and bounded XPC probes run off the UI thread.
        Task { [weak self] in
            guard let module=await Task.detached(priority:.userInitiated,operation:{try? Disk.verifiedModule()}).value else {
                self?.advance(.install);return
            }
            // No host app launch until the user has enabled the extension.
            guard await Task.detached(priority:.userInitiated,operation:{Disk.extensionEnabled(module)}).value else {
                self?.advance(.extensionSettings);return
            }
            guard await Setup.prepareContainer(module) else {
                self?.advance(.bootstrapFailure);return
            }
            let result=await Task.detached(priority:.userInitiated) {
                let enabled=Disk.extensionEnabled(module)
                let socket=enabled && (try? Disk.checkEventAccess()) != nil
                let installed=Setup.installed()
                let status=Setup.daemon.status
                let ready=socket && installed && status == .enabled ? Setup.clientsReady() : nil
                return Setup.step(module:true,enabled:enabled,socket:socket,installed:installed,status:status,reachable:ready,
                                  socketFolder:enabled && !socket ? Setup.state(Setup.directory) : .present)
            }.value
            self?.advance(result)
        }
    }
    private func advance(_ step:Setup.Step) {
        guard settingUp,!model.busy else {endSetup();return}
        do {
            switch step {
            case .install:
                _=Setup.prompt(.setupNeedsInstall,.done)
            case .bootstrapFailure:
                if Setup.prompt(.setupBootstrap,.setupCheck,.setupSkip)==0 {checkSetup();return}
            case .extensionSettings,.approve:
                let ext=step == .extensionSettings
                let answer=Setup.prompt(ext ? .setupExtension:.setupApprove,.loginItems,.setupCheck,.setupSkip)
                if answer==0 {
                    if ext, let module=try? Disk.verifiedModule() {
                        _=try? run("/usr/bin/pluginkit",["-a",module])
                    }
                    SMAppService.openSystemSettingsLoginItems()
                    if Setup.prompt(ext ? .setupExtension:.setupApprove,.setupCheck,.setupSkip)==0 {
                        checkSetup();return
                    }
                } else if answer==1 {checkSetup();return}
            case .createFolder:
                if try Setup.createFolder() {checkSetup();return}
            case .folder:
                if Setup.prompt(.setupSocket,.setupAccess,.setupSkip)==0 {
                    try Setup.folder()
                    checkSetup();return
                }
            case .register:
                let action=Setup.prompt(.setupService,.setupRegister,.setupManual,.setupSkip)
                if action==0 {try Setup.register();checkSetup();return}
                if action==1 {endSetup(remember:true);return}
            case .verify: checkSetup();return
            case .finished:
                _=Setup.prompt(.setupReady,.done)
                endSetup(remember:true);return
            case .offline:
                if Setup.prompt(.setupOffline,.setupCheck,.setupSkip)==0 {checkSetup();return}
            }
        } catch let failure as Failure { _=Setup.prompt(failure.key,.done) }
          catch { _=Setup.prompt(.setupTrouble,.done) }
        endSetup()
    }
    @objc func prepareUpdate() { prepareChange(removing:false) }
    @objc func prepareRemoval() { prepareChange(removing:true) }
    private func prepareChange(removing:Bool) {
        guard !model.busy,!settingUp else {return}
        settingUp=true
        model.remoteDialog=true
        defer {settingUp=false;model.remoteDialog=false}
        guard Setup.prompt(removing ? .setupRemoval:.setupUpdateNote,.cancel,.setupNext)==1 else {return}
        do {
            if removing && (Login.system.read() == .enabled || Login.system.read() == .requiresApproval) {
                try Login.system.set(false)
            }
            try Setup.unregister()
            UserDefaults.standard.removeObject(forKey:Setup.marker)
            if removing {_=Setup.prompt(.setupDisabled,.done)}
            NSApp.terminate(nil)
        } catch { _=Setup.prompt(.setupTrouble,.done) }
    }
}
#endif
