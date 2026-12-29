// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import CryptoKit
import Darwin

// The helper runs as the console user. Only a fixed, verified file in the
// directory we created can be passed to Installer, never a path from stdout.
struct DirectPackage {
    let directory:URL
    let version:String
    let installerHash:String
    let removerHash:String
    var installer:URL {directory.appendingPathComponent("MountPoint-\(version)-arm64-LOCAL.pkg")}
    var remover:URL {directory.appendingPathComponent("Remove-"+installer.lastPathComponent)}

    static func sha256(_ url:URL) throws -> String {
        let fd=open(url.path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK)
        guard fd>=0 else {throw UpdateFailure.integrity}
        let file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? file.close()}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_mode&S_IFMT==S_IFREG,info.st_uid==getuid(),
              info.st_nlink==1,info.st_size>0,info.st_size<=384*1024*1024,
              info.st_mode&0o022==0 else {throw UpdateFailure.integrity}
        var digest=SHA256()
        while let data=try file.read(upToCount:1024*1024),!data.isEmpty {digest.update(data:data)}
        return digest.finalize().map {String(format:"%02x",$0)}.joined()
    }
    func verify() throws {
        var info=stat()
        guard StableRelease.components(version) != nil,
              lstat(directory.path,&info)==0,info.st_mode&S_IFMT==S_IFDIR,
              info.st_uid==getuid(),info.st_mode&0o077==0,
              try Self.sha256(installer)==installerHash,
              try Self.sha256(remover)==removerHash else {throw UpdateFailure.integrity}
    }
}

enum UpdateFailure:Int32, Error {
    case tools=20,space,connection,integrity,build,cancelled
}

@MainActor final class DirectUpdate {
    private var worker:Process?
    private(set) var cancelled=false
    func cancel() {
        cancelled=true
        if let worker,worker.isRunning {worker.terminate()}
    }
    nonisolated static func prerequisites() -> Bool {
        guard getuid()>=501,getuid()==geteuid() else {return false}
        // Probe without executing a developer tool stub that could open an
        // unexpected system installation prompt during a background check.
        for args in [["/usr/bin/xcode-select","-p"],["/usr/bin/xcrun","--find","swiftc"],
                     ["/usr/bin/xcrun","--find","python3"]] {
            let tool=Process()
            tool.executableURL=URL(fileURLWithPath:args[0])
            tool.arguments=Array(args.dropFirst())
            tool.environment=["PATH":"/usr/bin:/bin:/usr/sbin:/sbin"]
            tool.standardInput=FileHandle.nullDevice
            tool.standardOutput=FileHandle.nullDevice
            tool.standardError=FileHandle.nullDevice
            do {try tool.run()} catch {return false}
            tool.waitUntilExit()
            if tool.terminationReason != .exit || tool.terminationStatus != 0 {return false}
        }
        return true
    }

    func prepare(_ release:StableRelease,installed:String,progress:(String)->Void) async throws -> DirectPackage {
        guard let version=StableRelease.components(release.version),let local=StableRelease.components(installed),
              local.lexicographicallyPrecedes(version),let hash=release.sourceHash,
              let script=Bundle.main.url(forResource:"SourceUpdate",withExtension:"py") else {throw UpdateFailure.integrity}
        guard await Task.detached(priority:.utility,operation:{Self.prerequisites()}).value else {throw UpdateFailure.tools}
        guard !cancelled else {throw UpdateFailure.cancelled}
        let fm=FileManager.default
        let root=try fm.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            .appendingPathComponent("MountPoint/Updates",isDirectory:true)
        let result=root.appendingPathComponent(release.version+"-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try fm.createDirectory(at:result,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        var completed=false
        defer {
            worker=nil
            if !completed {try? fm.removeItem(at:result)}
        }
        let process=Process(),pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:"/usr/bin/python3")
        process.arguments=["-I","-B","-S",script.path,release.version,hash,result.path]
        process.currentDirectoryURL=URL(fileURLWithPath:"/private/tmp",isDirectory:true)
        process.environment=["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","LANG":"en_US.UTF-8"]
        process.standardOutput=pipe
        process.standardInput=FileHandle.nullDevice
        process.standardError=FileHandle.nullDevice
        worker=process
        try process.run()
        var package:DirectPackage?
        do {
            for try await line in pipe.fileHandleForReading.bytes.lines {
                let fields=line.split(separator:" ").map(String.init)
                if fields.count==3,fields.first=="ready" {
                    package=DirectPackage(directory:result,version:release.version,installerHash:fields[1],removerHash:fields[2])
                } else {progress(line)}
            }
        } catch {
            if process.isRunning {process.terminate()}
        }
        await Task.detached(priority:.utility) {process.waitUntilExit()}.value
        guard !cancelled else {throw UpdateFailure.cancelled}
        guard process.terminationReason == .exit else {throw UpdateFailure.build}
        guard process.terminationStatus==0,let package else {
            throw UpdateFailure(rawValue:process.terminationStatus) ?? .build
        }
        try await Task.detached(priority:.utility) {try package.verify()}.value
        guard !cancelled else {throw UpdateFailure.cancelled}
        completed=true
        return package
    }
}
