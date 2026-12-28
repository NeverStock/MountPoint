// SPDX-License-Identifier: GPL-2.0-or-later
import Virtualization
import Darwin

// Runs only after a user-confirmed erase. No shell or user-selected executable,
// no network, no shares and no connection to the automatic drive service.
final class Formatter:NSObject,VZVirtualMachineDelegate {
    var vm:VZVirtualMachine!
    let output=Pipe()
    var stopped=false,verified=false
    func finished(){
        if stopped && verified {exit(0)}
    }
    func guestDidStop(_ virtualMachine:VZVirtualMachine){
        stopped=true;finished()
        DispatchQueue.main.asyncAfter(deadline:.now()+3){exit(74)}
    }
    func virtualMachine(_ virtualMachine:VZVirtualMachine,didStopWithError error:Error){exit(74)}
    func start(_ device:VZStorageDeviceAttachment,_ label:String) throws {
        let dir=Bundle.main.executableURL!.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Linux")
        let config=VZVirtualMachineConfiguration()
        let boot=VZLinuxBootLoader(kernelURL:dir.appendingPathComponent("LinuxKernel"))
        boot.initialRamdiskURL=dir.appendingPathComponent("Format.cpio.gz")
        boot.commandLine="console=hvc0 loglevel=3 panic=-1 mp_label="+label
        config.bootLoader=boot
        config.cpuCount=1;config.memorySize=256*1024*1024
        let port=VZVirtioConsoleDeviceSerialPortConfiguration()
        port.attachment=VZFileHandleSerialPortAttachment(fileHandleForReading:nil,fileHandleForWriting:output.fileHandleForWriting)
        config.serialPorts=[port];config.entropyDevices=[VZVirtioEntropyDeviceConfiguration()]
        config.storageDevices=[VZVirtioBlockDeviceConfiguration(attachment:device)]
        try config.validate()
        vm=VZVirtualMachine(configuration:config);vm.delegate=self
        DispatchQueue.global().async { [self] in
            var tail=Data()
            while true {
                let data=output.fileHandleForReading.availableData
                if data.isEmpty {break}
                FileHandle.standardError.write(data)
                tail.append(data)
                if tail.range(of:Data("MP_FORMAT_COMPLETE".utf8)) != nil {
                    DispatchQueue.main.async {self.verified=true;self.finished()}
                    break
                }
                tail=tail.suffix(32)
            }
        }
        vm.start { if case .failure(let error)=$0 {fputs("\(error)\n",stderr);exit(75)} }
    }
}
@main struct Main {
    static let formatter=Formatter()
    static func main() throws {
        let a=CommandLine.arguments
        guard getuid() != 0,a.count==7,["ext4","NTFS"].contains(a[1]),
              a[2].range(of:"^disk[0-9]+s1$",options:.regularExpression) != nil,
              let entry=UInt64(a[3]),entry>0,let length=UInt64(a[4]),length>=67108864,length<=Int64.max,length%512==0,
              let offset=Int64(a[5]),offset>0,offset%512==0,
              a[6].range(of:"^[A-Za-z0-9][A-Za-z0-9_-]{0,15}$",options:.regularExpression) != nil else {exit(64)}
        // Require a private pipe from the controller, never treat shell arguments as consent.
        guard isatty(STDIN_FILENO)==0, readLine()=="FORMAT "+a[3] else {exit(64)}
        let fd=open_format(a[2],entry,length,a[1]=="NTFS" ? 1:0)
        guard fd>=0 else {exit(19)}
        if a[1]=="NTFS" {exit(make_ntfs(fd,a[2],a[6],Int64(length/512),offset/512))}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        try formatter.start(VZDiskBlockDeviceStorageDeviceAttachment(fileHandle:handle,readOnly:false,synchronizationMode:.full),a[6])
        dispatchMain()
    }
}
