// SPDX-License-Identifier: GPL-2.0-or-later
import Virtualization
import Darwin

// One attachment, no host shares, no network adapter. Guest receives no
// device path, credentials, host directory or executable command from the UI.
final class Machine:NSObject,VZVirtualMachineDelegate,VZVirtioSocketListenerDelegate {
    var vm:VZVirtualMachine!
    var socket:VZVirtioSocketConnection?
    let listener=VZVirtioSocketListener()
    let console=Pipe()
    var stopped=false, clean=false
    var result:Int32?
    var label="", readOnly=true
    func start() throws {
        guard getuid() != 0, VZVirtualMachine.isSupported else {exit(75)}
        let args=CommandLine.arguments
        if args.count==2 && args[1]=="--service-status" {exit(guest_status(nil))}
        if args.count==3 && args[1]=="--service-check" {exit(guest_status(args[2]))}
        let service = args.count==6 && args[5]=="--service"
        guard args.count==5 || service, ["ro","rw"].contains(args[4]) else {exit(64)}
        readOnly=args[4]=="ro"
        let executable=URL(fileURLWithPath:args[0]).deletingLastPathComponent()
        #if FIXTURE
        let dir=executable
        #else
        let dir=executable.deletingLastPathComponent().appendingPathComponent("Resources/Linux")
        #endif
        let c=VZVirtualMachineConfiguration()
        let b=VZLinuxBootLoader(kernelURL:dir.appendingPathComponent("LinuxKernel"))
        b.initialRamdiskURL=dir.appendingPathComponent("Guest.cpio.gz")
        b.commandLine="console=hvc0 loglevel=3 panic=-1"+(readOnly ? "" : " mp_write")
        c.bootLoader=b;c.cpuCount=2
        c.memorySize=512*1024*1024
        let port=VZVirtioConsoleDeviceSerialPortConfiguration()
        port.attachment=VZFileHandleSerialPortAttachment(fileHandleForReading:nil,fileHandleForWriting:console.fileHandleForWriting)
        c.serialPorts=[port]
        c.entropyDevices=[VZVirtioEntropyDeviceConfiguration()]
        c.socketDevices=[VZVirtioSocketDeviceConfiguration()]
        let attachment:VZStorageDeviceAttachment
        #if FIXTURE
        let url=URL(fileURLWithPath:args[1])
        guard url.pathExtension=="img",url.deletingLastPathComponent().path==FileManager.default.currentDirectoryPath,
              (try url.resourceValues(forKeys:[.isRegularFileKey])).isRegularFile==true else {exit(64)}
        label="MPLab"
        attachment=try VZDiskImageStorageDeviceAttachment(url:url,readOnly:readOnly,cachingMode:.uncached,synchronizationMode:.full)
        #else
        guard let part=Partition(args[1]), String(part.token)==args[2], String(part.size)==args[3],
              readOnly || part.writable else {exit(41)}
        label="MountPoint "+part.id
        let fd=open_volume(part.id,part.token,part.size,readOnly ? 1:0,service ? 1:0)
        guard fd>=0 else {exit((-56 ... -51).contains(fd) ? -fd : 19)}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        guard let current=Partition(part.id),current.token==part.token,current.size==part.size,
              current.uuid==part.uuid,current.family==part.family else {exit(41)}
        attachment=try VZDiskBlockDeviceStorageDeviceAttachment(fileHandle:handle,readOnly:readOnly,synchronizationMode:.full)
        #endif
        c.storageDevices=[VZVirtioBlockDeviceConfiguration(attachment:attachment)]
        try c.validate()
        vm=VZVirtualMachine(configuration:c)
        vm.delegate=self;listener.delegate=self
        guard let device=vm.socketDevices.first as? VZVirtioSocketDevice else {exit(75)}
        device.setSocketListener(listener,forPort:9701)
        DispatchQueue.global(qos:.utility).async { [self] in
            var tail=Data()
            let marker=Data("MP_CLEAN".utf8)
            while true {
                let chunk=console.fileHandleForReading.availableData
                if chunk.isEmpty {break}
                #if DEBUG_LOG
                FileHandle.standardError.write(chunk)
                #endif
                tail.append(chunk)
                if tail.range(of:marker) != nil {
                    DispatchQueue.main.async {self.clean=true;self.complete()}
                    break
                }
                tail=tail.suffix(marker.count)
            }
        }
        vm.start { rc in if case .failure(let error)=rc {fputs("\(error)\n",stderr);exit(75)} }
        DispatchQueue.main.asyncAfter(deadline:.now()+45){[self] in if socket==nil {exit(76)} }
    }
    func listener(_ listener:VZVirtioSocketListener,shouldAcceptNewConnection connection:VZVirtioSocketConnection,
                  from socketDevice:VZVirtioSocketDevice)->Bool {
        guard socket==nil else {return false}
        socket=connection
        let fd=connection.fileDescriptor,base=label,ro=readOnly
        DispatchQueue.global(qos:.userInitiated).async {
            let rc=publish_volume(fd,base,ro ? 1:0)
            shutdown(fd,SHUT_RDWR)
            DispatchQueue.main.async {
                self.result=rc;self.complete()
                DispatchQueue.main.asyncAfter(deadline:.now()+120) {exit(74)}
            }
        }
        return true
    }
    func complete() {
        guard stopped,let rc=result else {return}
        if rc != 0 {exit(rc)}
        if clean {exit(0)}
    }
    func guestDidStop(_ virtualMachine:VZVirtualMachine){
        stopped=true
        if socket==nil {exit(76)}
        complete()
        DispatchQueue.main.asyncAfter(deadline:.now()+2){exit(74)}
    }
    func virtualMachine(_ virtualMachine:VZVirtualMachine,didStopWithError error:Error){exit(74)}
}
@main struct Main {
    static let machine=Machine()
    static func main(){
        signal(SIGPIPE,SIG_IGN)
        do {try machine.start()} catch {fputs("\(error)\n",stderr);exit(75)}
        dispatchMain()
    }
}
