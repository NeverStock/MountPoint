// SPDX-License-Identifier: GPL-2.0-or-later
import Virtualization
import Darwin

// One short-lived VM per attempt. No network, host shares, or other disks.
// A successful guest message alone never authorizes a real repair.
final class JournalGuest:NSObject,VZVirtualMachineDelegate {
    private var vm:VZVirtualMachine!
    private var stopped=false,verified=false
    private let output=Pipe()
    private var device:FileHandle!
    private var preview=true
    private var length:UInt64=0, fingerprint:UInt64=0
    private func finish() {
        guard stopped && verified else {return}
        if preview {
            // The host must still see exactly the original, unclean journal.
            var current:UInt64=0
            guard mp_ntfs_probe_id(device.fileDescriptor,length,&current,nil)==1,
                  current==fingerprint else {exit(74)}
            print(fingerprint)
        } else {
            guard fsync(device.fileDescriptor)==0,
                  mp_ntfs_probe(device.fileDescriptor,length)==0 else {exit(74)}
        }
        exit(0)
    }
    func guestDidStop(_ virtualMachine:VZVirtualMachine) {
        stopped=true;finish()
        DispatchQueue.main.asyncAfter(deadline:.now()+2) {exit(74)}
    }
    func virtualMachine(_ virtualMachine:VZVirtualMachine,didStopWithError error:Error){exit(74)}
    func run(_ fd:Int32,_ size:UInt64,_ expected:UInt64,_ storage:VZStorageDeviceAttachment) throws {
        preview=expected==0
        length=size
        device=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        var firstSector:UInt64=0
        let result=mp_ntfs_probe_id(fd,size,&fingerprint,&firstSector)
        if result==0 && preview {exit(10)}
        guard result==1,firstSector>0,firstSector<=size/512-16,fingerprint != 0,preview || fingerprint==expected else {exit(65)}
        let dir=Bundle.main.executableURL!.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Linux")
        let config=VZVirtualMachineConfiguration()
        let boot=VZLinuxBootLoader(kernelURL:dir.appendingPathComponent("LinuxKernel"))
        boot.initialRamdiskURL=dir.appendingPathComponent("Repair.cpio.gz")
        boot.commandLine="console=hvc0 loglevel=3 panic=-1 "+(preview ? "mp_preview=1 journal_sector="+String(firstSector):"mp_commit=1")
        config.bootLoader=boot
        config.cpuCount=1
        config.memorySize=512*1024*1024
        let port=VZVirtioConsoleDeviceSerialPortConfiguration()
        port.attachment=VZFileHandleSerialPortAttachment(fileHandleForReading:nil,fileHandleForWriting:output.fileHandleForWriting)
        config.serialPorts=[port]
        config.entropyDevices=[VZVirtioEntropyDeviceConfiguration()]
        config.storageDevices=[VZVirtioBlockDeviceConfiguration(attachment:storage)]
        try config.validate()
        vm=VZVirtualMachine(configuration:config);vm.delegate=self
        let marker=Data((preview ? "MP_PREVIEW_COMPLETE":"MP_REPLAY_COMPLETE").utf8)
        DispatchQueue.global().async { [self] in
            var line=Data()
            while true {
                let data=output.fileHandleForReading.availableData
                if data.isEmpty {return}
                #if JOURNAL_IMAGE_TEST
                FileHandle.standardError.write(data)
                #endif
                for byte in data {
                    if byte==10 {
                        if line.last==13 {line.removeLast()}
                        if line==marker {DispatchQueue.main.async {self.verified=true;self.finish()}}
                        line.removeAll(keepingCapacity:true)
                    } else if line.count<128 {line.append(byte)}
                }
            }
        }
        if preview {DispatchQueue.main.asyncAfter(deadline:.now()+120){exit(74)}}
        // Never terminate a real write on a timer.
        vm.start {if case .failure=$0 {exit(75)}}
    }
}

@main struct Main {
    static let guest=JournalGuest()
    static func main() throws {
        let args=CommandLine.arguments
        guard getuid() != 0, getuid()==geteuid(),VZVirtualMachine.isSupported else {exit(64)}
        #if JOURNAL_IMAGE_TEST
        // Compiled only by the test suite. No /dev nodes or existing disk images
        // supplied directly by the caller are ever attached by the product.
        guard args.count==3,let expected=UInt64(args[2]) else {exit(64)}
        let url=URL(fileURLWithPath:args[1])
        let fd=open(url.path,(expected==0 ? O_RDONLY:O_RDWR)|O_NOFOLLOW)
        var st=stat()
        guard fd>=0,fstat(fd,&st)==0,(st.st_mode&S_IFMT)==S_IFREG,
              st.st_uid==getuid(),st.st_nlink==1,st.st_size>0 else {exit(64)}
        let size=UInt64(st.st_size)
        let storage=try VZDiskImageStorageDeviceAttachment(url:url,readOnly:expected==0,cachingMode:.uncached,synchronizationMode:.full)
        #else
        guard args.count==5, args[1].range(of:"^disk[0-9]+s[0-9]+$",options:.regularExpression) != nil,
              let token=UInt64(args[2]),token>0,let size=UInt64(args[3]),size>=67108864,size<=Int64.max,size%512==0,
              let expected=UInt64(args[4]),isatty(STDIN_FILENO)==0,
              readLine()==(expected==0 ? "PREVIEW ":"RECOVER ")+args[2] else {exit(64)}
        let fd=open_journal(args[1],token,size,expected==0 ? 1:0)
        guard fd>=0 else {exit(19)}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:false)
        let storage=try VZDiskBlockDeviceStorageDeviceAttachment(fileHandle:handle,readOnly:expected==0,synchronizationMode:.full)
        #endif
        try guest.run(fd,size,expected,storage)
        dispatchMain()
    }
}
