// SPDX-License-Identifier: GPL-2.0-or-later
// Default mode is offline, including Homebrew. --live only reads GitHub metadata.
import Foundation

@main struct UpdatesTest {
    static func main() async throws {
        typealias Release=StableRelease
        if CommandLine.arguments.contains("--installed") {
            // CI checks the already installed formula without updating or installing another version.
            guard let latest=try await Release.fetch(installed:"0.0.0") else {throw Release.Problem.unavailable}
            let pkg=try BrewUpdate.prepare(latest) { path,args in
                if path==BrewUpdate.tool {
                    if args==["update"] || args==["tap","NeverStock/mountpoint"] {return ""}
                    precondition(["--prefix","--repository","info","test"].contains(args[0]))
                }
                return try BrewUpdate.run(path,args)
            }
            precondition(FileManager.default.fileExists(atPath:pkg.path))
            print("PASS installed formula, GitHub source checksum and package path")
            return
        }
        if CommandLine.arguments.contains("--live") {
            guard let latest=try await Release.fetch(installed:"0.0.0"),let hash=latest.sourceHash else {throw Release.Problem.unavailable}
            print(latest.version,hash)
            return
        }
        let hash=String(repeating:"a",count:64)
        func fixture(_ tag:String, draft:Bool=false, pre:Bool=false, host:String="github.com") throws -> Release? {
            let row:[String:Any]=["tag_name":tag,"draft":draft,"prerelease":pre,
                "html_url":"https://"+host+"/NeverStock/MountPoint/releases/tag/"+tag,
                "assets":[["name":"MountPoint-1.10.0-source.zip","digest":"sha256:"+hash]]]
            return try Release.newer(JSONSerialization.data(withJSONObject:row),than:"1.9.9")
        }
        let same=try fixture("v1.9.9"),old=try fixture("v1.2.1")
        let draft=try fixture("v2.0.0",draft:true),pre=try fixture("v2.0.0",pre:true)
        precondition(same==nil && old==nil && draft==nil && pre==nil)
        for bad in ["v1.2","v2.0.0-beta","v02.0.0","v1.99999999999999999999.2","2.0.0","v2.0.0/.."] {
            do {_=try fixture(bad);fatalError("invalid tag")} catch {}
        }
        do {_=try fixture("v2.0.0",host:"example.org");fatalError("foreign URL")} catch {}
        let release=try fixture("v1.10.0")!
        precondition(release.sourceHash==hash && release.version=="1.10.0")
        precondition(release.action(hasBrew:false,busy:false) == .releasePage)
        precondition(release.action(hasBrew:true,busy:true) == .eject)
        precondition(release.action(hasBrew:true,busy:false) == .build)
        precondition(Release(version:"1.10.0",digest:nil).action(hasBrew:true,busy:false) == .releasePage)
        print("PASS stable versions, drafts, prereleases, invalid tags, URL and update routes")
        let domain="local.mountpoint.update-test."+UUID().uuidString
        let prefs=UpdatePreferences(defaults:UserDefaults(suiteName:domain)!)
        defer {prefs.defaults.removePersistentDomain(forName:domain)}
        let now=Date()
        precondition(prefs.enabled && prefs.delay(now:now)==0)
        prefs.last=now
        precondition(prefs.delay(now:now.addingTimeInterval(3600))==82800)
        precondition(prefs.delay(now:now.addingTimeInterval(86400))==0)
        prefs.enabled=false
        prefs.offered("1.10.0")
        let restart=UpdatePreferences(defaults:UserDefaults(suiteName:domain)!)
        precondition(!restart.enabled && !restart.shouldOffer("1.10.0") && restart.shouldOffer("1.11.0"))
        print("PASS daily scheduling, opt-out and duplicate prompt suppression")
        for mode in ["upgrade","install","already","badHash","badOrigin","badVersion","badPath","failedTest"] {
            var writes=[String]()
            let prefix="/opt/homebrew/Cellar/mountpoint/1.10.0/libexec/"
            let package=prefix+"MountPoint-1.10.0-arm64-LOCAL.pkg"
            let runner:BrewUpdate.Runner={ path,args in
                if path=="/usr/bin/git" {return mode=="badOrigin" ? "https://example.org":"https://github.com/NeverStock/homebrew-mountpoint.git"}
                if path==prefix+"mountpoint-setup" {
                    switch args[0] {
                    case "--version": return "MountPoint 1.10.0"
                    case "verify": return "MountPoint 1.10.0 packages verified"
                    case "path": return mode=="badPath" ? "/tmp/test.pkg":package+"\n"+prefix+"Remove.pkg"
                    default: fatalError("unexpected setup action")
                    }
                }
                precondition(path==BrewUpdate.tool)
                switch args[0] {
                case "--prefix":return "/opt/homebrew"
                case "update","tap":return ""
                case "--repository":return "/opt/homebrew/Library/Taps/neverstock/homebrew-mountpoint"
                case "info":
                    let source=["url":"https://github.com/NeverStock/MountPoint/releases/download/v1.10.0/MountPoint-1.10.0-source.zip","checksum":mode=="badHash" ? "":hash]
                    let info:[String:Any]=["versions":["stable":mode=="badVersion" ? "1.9.0":"1.10.0"],
                        "urls":["stable":source],"installed":mode=="install" ? []:[["version":mode=="already" ? "1.10.0":"1.9.9"]]]
                    return String(decoding:try JSONSerialization.data(withJSONObject:["formulae":[info]]),as:UTF8.self)
                case "upgrade","install":precondition(args==[args[0],BrewUpdate.formula]);writes.append(args[0]);return ""
                case "test":if mode=="failedTest" {throw Release.Problem.package};return ""
                default:fatalError("unexpected brew command")
                }
            }
            let result=try? BrewUpdate.prepare(release,using:runner)
            if ["install","upgrade","already"].contains(mode) {
                precondition(result?.path==package && writes==(mode=="already" ? []:[mode]))
            } else {
                precondition(result==nil)
                if ["badHash","badOrigin","badVersion"].contains(mode) {precondition(writes.isEmpty)}
            }
        }
        print("PASS Homebrew command simulation, pin checks, build failure and installer path")
    }
}
