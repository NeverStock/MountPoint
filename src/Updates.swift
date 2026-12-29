// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

struct StableRelease: Equatable {
    let version: String
    let digest: String?
    var page: URL { URL(string:"https://github.com/NeverStock/MountPoint/releases/tag/v"+version)! }
    static let api = URL(string:"https://api.github.com/repos/NeverStock/MountPoint/releases/latest")!
    enum Problem: Error { case invalidResponse, unavailable, package }
    private struct Payload: Decodable {
        let tag_name, html_url: String
        let draft, prerelease: Bool
        struct Asset: Decodable { let name:String; let digest:String? }
        let assets:[Asset]
    }
    static func components(_ value:String) -> [Int]? {
        let parts=value.split(separator:".",omittingEmptySubsequences:false)
        guard parts.count==3 else {return nil}
        let numbers=parts.compactMap { part -> Int? in
            guard part.count<=9,let n=Int(part),n>=0,String(n)==part else {return nil}
            return n
        }
        return numbers.count==3 ? numbers:nil
    }
    static func newer(_ data:Data, than installed:String) throws -> Self? {
        let payload=try JSONDecoder().decode(Payload.self,from:data)
        guard !payload.draft,!payload.prerelease else {return nil}
        let v=String(payload.tag_name.dropFirst())
        guard payload.tag_name.first=="v", let remote=components(v),let local=components(installed),
              payload.html_url==Self(version:v,digest:nil).page.absoluteString else {throw Problem.invalidResponse}
        guard local.lexicographicallyPrecedes(remote) else {return nil}
        let sources=payload.assets.filter{$0.name=="MountPoint-\(v)-source.zip"}
        let digest=sources.count==1 ? sources[0].digest:nil
        return Self(version:v,digest:digest)
    }
    enum Action:Equatable {case releasePage, eject, build}
    func action(busy:Bool) -> Action {
        guard sourceHash != nil else {return .releasePage}
        return busy ? .eject:.build
    }
    var sourceHash:String? {
        guard let digest, digest.hasPrefix("sha256:"),digest.utf8.count==71 else {return nil}
        let hash=String(digest.dropFirst(7))
        return hash.allSatisfy{"0123456789abcdef".contains($0)} ? hash:nil
    }
    static func fetch(installed:String) async throws -> Self? {
        let config=URLSessionConfiguration.ephemeral
        config.httpCookieStorage=nil
        config.urlCache=nil
        config.urlCredentialStorage=nil
        config.timeoutIntervalForRequest=12
        config.timeoutIntervalForResource=20
        let session=URLSession(configuration:config)
        defer {session.invalidateAndCancel()}
        var request=URLRequest(url:api)
        request.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
        request.setValue("MountPoint",forHTTPHeaderField:"User-Agent")
        let (bytes,response)=try await session.bytes(for:request)
        guard let http=response as? HTTPURLResponse,http.statusCode==200,http.url==api else {throw Problem.unavailable}
        var data=Data()
        for try await byte in bytes {
            guard data.count<262144 else {throw Problem.invalidResponse}
            data.append(byte)
        }
        return try newer(data,than:installed)
    }
}

struct UpdatePreferences {
    let defaults:UserDefaults
    static let day:TimeInterval=86400
    var enabled:Bool {
        get { !defaults.bool(forKey:"DisableReleaseChecks") }
        nonmutating set { defaults.set(!newValue,forKey:"DisableReleaseChecks") }
    }
    var last:Date? {
        get { defaults.object(forKey:"LastReleaseCheck") as? Date }
        nonmutating set { defaults.set(newValue,forKey:"LastReleaseCheck") }
    }
    func delay(now:Date) -> TimeInterval {
        guard let last,last<=now else {return 0}
        return max(0,Self.day-now.timeIntervalSince(last))
    }
    func shouldOffer(_ version:String) -> Bool {defaults.string(forKey:"OfferedRelease") != version}
    func offered(_ version:String) {defaults.set(version,forKey:"OfferedRelease")}
}

// Only the standard Apple silicon installation. Never interpret a command, package
// path or download URL supplied by a release description.
struct BrewUpdate {
    static let root="/opt/homebrew"
    static let tool=root+"/bin/brew"
    static let formula="NeverStock/mountpoint/mountpoint"
    typealias Runner=(String,[String]) throws -> String
    static func run(_ path:String,_ args:[String]) throws -> String {
        let process=Process(), pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:path)
        process.arguments=args
        process.environment=[
            "HOME":NSHomeDirectory(),"USER":NSUserName(),"LOGNAME":NSUserName(),
            "PATH":root+"/bin:/usr/bin:/bin:/usr/sbin:/sbin","LANG":"en_US.UTF-8",
            "TMPDIR":NSTemporaryDirectory(),"HOMEBREW_NO_AUTO_UPDATE":"1",
            "HOMEBREW_NO_ANALYTICS":"1","HOMEBREW_NO_INSTALL_CLEANUP":"1",
            "GIT_TERMINAL_PROMPT":"0","NONINTERACTIVE":"1"]
        process.currentDirectoryURL=URL(fileURLWithPath:NSHomeDirectory())
        process.standardOutput=pipe
        process.standardInput=FileHandle.nullDevice
        process.standardError=FileHandle.nullDevice
        try process.run()
        let bytes=pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit,process.terminationStatus==0 else {throw StableRelease.Problem.package}
        return String(decoding:bytes,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    }
    private struct Info:Decodable {
        struct Formula:Decodable {
            struct Version:Decodable {let stable:String}
            struct URLs:Decodable {
                struct Source:Decodable {let url,checksum:String}
                let stable:Source
            }
            struct Installed:Decodable {let version:String}
            let versions:Version, urls:URLs, installed:[Installed]
        }
        let formulae:[Formula]
    }
    static func prepare(_ release:StableRelease,using call:Runner=run) throws -> URL {
        let version=release.version
        guard StableRelease.components(version) != nil,let hash=release.sourceHash else {throw StableRelease.Problem.package}
        let prefix=root+"/Cellar/mountpoint/"+version
        let setup=prefix+"/libexec/mountpoint-setup"
        let package=prefix+"/libexec/MountPoint-"+version+"-arm64-LOCAL.pkg"
        func brew(_ args:String...) throws -> String { try call(tool,args) }
        guard try brew("--prefix")==root else {throw StableRelease.Problem.package}
        _=try brew("update")
        _=try brew("tap","NeverStock/mountpoint")
        let repo=try brew("--repository","NeverStock/mountpoint")
        guard repo==root+"/Library/Taps/neverstock/homebrew-mountpoint" else {throw StableRelease.Problem.package}
        let origin=try call("/usr/bin/git",["-C",repo,"remote","get-url","origin"]).lowercased()
        let canonical="https://github.com/neverstock/homebrew-mountpoint"
        guard origin==canonical || origin==canonical+".git" else {throw StableRelease.Problem.package}
        let info=try JSONDecoder().decode(Info.self,from:Data(try brew("info","--json=v2",formula).utf8))
        let url="https://github.com/NeverStock/MountPoint/releases/download/v\(version)/MountPoint-\(version)-source.zip"
        guard info.formulae.count==1,let f=info.formulae.first,f.versions.stable==version,
              f.urls.stable.url==url,f.urls.stable.checksum==hash else {throw StableRelease.Problem.package}
        if f.installed.isEmpty {
            _=try brew("install",formula)
        } else if !f.installed.contains(where:{$0.version==version}) {
            _=try brew("upgrade",formula)
        }
        _=try brew("test",formula)
        guard try call(setup,["--version"])=="MountPoint "+version,
              try call(setup,["verify"])=="MountPoint "+version+" packages verified",
              try call(setup,["path"]).components(separatedBy:"\n").first==package else {throw StableRelease.Problem.package}
        return URL(fileURLWithPath:package)
    }
}

#if !BRIDGE_PANEL && (!BRIDGE_IMAGE_TEST || BRIDGE_WINDOW_TEST) && !UPDATE_TEST
import AppKit

final class UpdateMonitor {
    let preferences=UpdatePreferences(defaults:.standard)
    var timer:Timer?
    var checking=false
    var manual=false
    var presenting=false
    var deferredOffer:StableRelease?
    var progress:NSAlert?
    var direct:DirectUpdate?
}

@MainActor extension Delegate {
    func scheduleReleaseCheck() {
        updates.timer?.invalidate()
        updates.timer=nil
        guard updates.preferences.enabled,!updates.checking else {return}
        let delay=max(30,updates.preferences.delay(now:Date()))
        let timer=Timer.scheduledTimer(timeInterval:delay,target:self,selector:#selector(automaticReleaseCheck),userInfo:nil,repeats:false)
        timer.tolerance=min(900,delay/8)
        updates.timer=timer
    }
    @objc private func automaticReleaseCheck() {checkRelease(manual:false)}
    @objc func toggleReleaseChecks() {
        updates.preferences.enabled.toggle()
        if !updates.preferences.enabled {updates.deferredOffer=nil}
        scheduleReleaseCheck()
    }
    @objc func manualReleaseCheck() { checkRelease(manual:true) }

    func checkRelease(manual:Bool) {
        guard manual || updates.preferences.enabled else {return}
        guard !updates.presenting,!model.installingUpdate else {return}
        if updates.checking {
            if manual {updates.manual=true}
            return
        }
        guard !settingUp else {return}
        updates.checking=true
        updates.manual=manual
        model.checkingRelease=true
        updates.timer?.invalidate()
        updates.preferences.last=Date()
        Task { [weak self] in
            let result:Result<StableRelease?,Error>
            do {result = .success(try await StableRelease.fetch(installed:appVersion))}
            catch {result = .failure(error)}
            guard let self else {return}
            updates.checking=false
            model.checkingRelease=false
            scheduleReleaseCheck()
            guard updates.manual || updates.preferences.enabled else {return}
            switch result {
            case .failure:
                if updates.manual && !settingUp { _=updateDialog(tr(.updateFailed),[.done]) }
            case .success(let release):
                updates.deferredOffer=nil
                model.newVersion=release?.version
                guard !settingUp else {return}
                if let release {
                    if updates.manual || (!model.busy && !model.remoteDialog && updates.preferences.shouldOffer(release.version)) {
                        offer(release)
                    } else if updates.preferences.shouldOffer(release.version) {
                        updates.deferredOffer=release
                    }
                } else if updates.manual { _=updateDialog(tr(.updateCurrent),[.done]) }
            }
        }
    }
    func presentDeferredOffer() {
        guard let release=updates.deferredOffer,!model.busy,!model.remoteDialog,
              !settingUp,!updates.checking,!updates.presenting,updates.preferences.enabled else {return}
        updates.deferredOffer=nil
        offer(release)
    }
    private func updateDialog(_ message:String,_ buttons:[Phrase],title:String="MountPoint "+appVersion) -> Int {
        let alert=NSAlert()
        alert.messageText=title
        alert.informativeText=message
        for key in buttons {alert.addButton(withTitle:tr(key))}
        if buttons.count>1 {
            alert.buttons.first?.keyEquivalent=""
            alert.buttons.last?.keyEquivalent="\u{1b}"
        }
        NSApp.activate(ignoringOtherApps:true)
        return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }
    private func offer(_ release:StableRelease) {
        guard !updates.presenting,!model.installingUpdate else {return}
        updates.presenting=true
        defer {updates.presenting=false}
        updates.preferences.offered(release.version)
        let title=tr(.updateAvailable,release.version)
        let action=release.action(busy:model.busy)
        var buttons=[Phrase]()
        if action == .build {
            buttons.append(.directUpdate)
            if FileManager.default.isExecutableFile(atPath:BrewUpdate.tool) {buttons.append(.updateNow)}
        }
        buttons += [.releasePage,.setupSkip]
        let message:Phrase=action == .eject ? .updateEject : action == .build ? .updateNote:.updateSource
        let answer=updateDialog(tr(message),buttons,title:title)
        guard buttons.indices.contains(answer) else {return}
        switch buttons[answer] {
        case .releasePage: NSWorkspace.shared.open(release.page)
        case .directUpdate,.updateNow:
            guard !model.busy,!settingUp,!model.remoteDialog else {
                _=updateDialog(tr(.updateEject),[.done]);return
            }
            buildUpdate(release,direct:buttons[answer] == .directUpdate)
        default: break
        }
    }
    @objc private func cancelBuild(_ sender:NSButton) {
        sender.isEnabled=false
        updates.direct?.cancel()
    }
    private func buildUpdate(_ release:StableRelease,direct:Bool) {
        model.installingUpdate=true
        settingUp=true
        let alert=NSAlert()
        alert.messageText="MountPoint "+release.version
        let job=direct ? DirectUpdate():nil
        updates.direct=job
        alert.informativeText=tr(direct ? .updateDownload:.updateProgress)
        let bar=NSProgressIndicator(frame:NSRect(x:0,y:0,width:280,height:16))
        bar.isIndeterminate=true
        bar.startAnimation(nil)
        alert.accessoryView=bar
        if direct {
            let cancel=alert.addButton(withTitle:tr(.cancel))
            cancel.target=self;cancel.action=#selector(cancelBuild(_:))
            cancel.keyEquivalent="\u{1b}"
        } else {alert.addButton(withTitle:tr(.done)).isEnabled=false}
        alert.window.makeKeyAndOrderFront(nil)
        updates.progress=alert
        Task {
            var package:URL?
            var verified:DirectPackage?
            var problem:Phrase? = .updateBuildError
            if let job {
                do {
                    let result=try await job.prepare(release,installed:appVersion) { message in
                        guard !job.cancelled else {return}
                        let fields=message.split(separator:" ")
                        if fields.first=="download",fields.count==3,let n=Int(fields[1]),let total=Int(fields[2]),total>0 {
                            bar.stopAnimation(nil);bar.isIndeterminate=false
                            bar.maxValue=Double(total);bar.doubleValue=Double(n-1)
                            alert.informativeText=tr(.updateDownload)+"  \(n)/\(total)"
                        } else {
                            bar.isIndeterminate=true;bar.startAnimation(nil)
                            alert.informativeText=tr(message=="build" ? .updateProgress:message=="verify" ? .updateVerify:.updateDownload)
                        }
                        alert.layout()
                    }
                    verified=result
                    package=result.installer
                } catch let error as UpdateFailure {
                    switch error {
                    case .tools:problem = .updateTools
                    case .space:problem = .updateSpace
                    case .connection:problem = .updateConnection
                    case .integrity:problem = .updateIntegrity
                    case .cancelled:problem=nil
                    case .build:break
                    }
                } catch {}
            } else {
                package=await Task.detached(priority:.utility) {try? BrewUpdate.prepare(release)}.value
            }
            updates.direct=nil
            bar.stopAnimation(nil)
            alert.window.orderOut(nil)
            updates.progress=nil
            defer {
                settingUp=false
                model.installingUpdate=false
                scheduleReleaseCheck()
                if !model.busy {model.schedule()}
            }
            guard let package,!model.busy,FileManager.default.fileExists(atPath:package.path) else {
                if let problem,updateDialog(tr(problem),[.releasePage,.done])==0 {NSWorkspace.shared.open(release.page)}
                return
            }
            guard updateDialog(tr(.updateReady),[.setupNext,.cancel])==0,!model.busy else {return}
            if let verified {
                do {try await Task.detached(priority:.utility) {try verified.verify()}.value}
                catch { _=updateDialog(tr(.updateIntegrity),[.done]);return }
            }
            var console=stat()
            guard !model.busy,!model.remoteDialog,Bundle.main.bundleURL.path=="/Applications/MountPoint.app",
                  stat("/dev/console",&console)==0,console.st_uid==getuid() else {
                _=updateDialog(tr(.setupNeedsInstall),[.done]);return
            }
            let registered=Setup.daemon.status == .enabled
            do {
                try Setup.unregister()
                let open=Process()
                open.executableURL=URL(fileURLWithPath:"/usr/bin/open")
                open.arguments=["-a","/System/Library/CoreServices/Installer.app",package.path]
                let launched:Bool
                do {
                    try open.run()
                    open.waitUntilExit()
                    launched=open.terminationStatus==0
                } catch {launched=false}
                guard launched else {
                    if registered {try? Setup.register()}
                    _=updateDialog(tr(.updateBuildError),[.done])
                    return
                }
                UserDefaults.standard.removeObject(forKey:Setup.marker)
                model.installingUpdate=false
                NSApp.terminate(nil)
            } catch { _=Setup.prompt(.setupTrouble,.done) }
        }
    }
}
#endif
