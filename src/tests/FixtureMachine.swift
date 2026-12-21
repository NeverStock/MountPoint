import Virtualization
class Delegate:NSObject,VZVirtualMachineDelegate {
 func guestDidStop(_ virtualMachine:VZVirtualMachine){exit(0)}
 func virtualMachine(_ virtualMachine:VZVirtualMachine,didStopWithError error:Error){print(error);exit(2)}
}
let c=VZVirtualMachineConfiguration()
let b=VZLinuxBootLoader(kernelURL:URL(fileURLWithPath:"LinuxKernel"))
b.initialRamdiskURL=URL(fileURLWithPath:"Guest.cpio.gz")
b.commandLine="console=hvc0 loglevel=4 panic=-1 " + CommandLine.arguments.dropFirst(2).joined(separator:" ")
c.bootLoader=b
c.cpuCount=2
c.memorySize=768*1024*1024
let port=VZVirtioConsoleDeviceSerialPortConfiguration()
port.attachment=VZFileHandleSerialPortAttachment(fileHandleForReading:nil,fileHandleForWriting:.standardOutput)
c.serialPorts=[port]
c.entropyDevices=[VZVirtioEntropyDeviceConfiguration()]
c.socketDevices=[VZVirtioSocketDeviceConfiguration()]
let url=URL(fileURLWithPath:CommandLine.arguments[1])
guard url.pathExtension=="img",url.deletingLastPathComponent().path==FileManager.default.currentDirectoryPath else { exit(1) }
let attachment=try VZDiskImageStorageDeviceAttachment(url:url,readOnly:false,cachingMode:.uncached,synchronizationMode:.full)
c.storageDevices=[VZVirtioBlockDeviceConfiguration(attachment:attachment)]
try c.validate()
let vm=VZVirtualMachine(configuration:c)
let d=Delegate()
vm.delegate=d
vm.start { result in if case .failure(let error)=result { print(error); exit(1) } }
DispatchQueue.main.asyncAfter(deadline:.now()+25) {exit(3)}
dispatchMain()
