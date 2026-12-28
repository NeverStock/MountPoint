// SPDX-License-Identifier: GPL-2.0-or-later
#if FORMAT_LAB
import Foundation
struct ImageFailure:Error {init(_ s:String){}}
@main struct Lab {
    static func main() throws {
        let a=CommandLine.arguments
        guard a.count==3,let f=VolumeFormat(rawValue:a[1]),let d=try Inventory.scan().first,d.bus=="Disk Image", d.id==a[2],
              d.size==335544320 else {exit(64)}
        let invalid=FormatRequest(token:d.token,proof:"",name:"TRIAL",format:f)
        let swapped=FormatRequest(token:d.token+"1",proof:d.confirmation,name:"TRIAL",format:f)
        precondition(!invalid.valid(for:d) && !swapped.valid(for:d))
        let stale=ExternalDrive(id:d.id,token:d.token,bus:d.bus,hardware:d.hardware,size:d.size,removable:d.removable,
            volumes:d.volumes,restriction:nil,layout:["different"],sector:d.sector)
        let protected=ExternalDrive(id:d.id,token:d.token,bus:d.bus,hardware:d.hardware,size:d.size,removable:d.removable,
            volumes:d.volumes,restriction:.protectedMedia,layout:d.layout,sector:d.sector)
        let task=FormatRequest(token:d.token,proof:d.confirmation,name:"MPTRIAL",format:f)
        guard task.valid(for:d),!task.valid(for:protected) else {exit(65)}
        do {try DiskFormat.perform(task,on:stale);exit(66)}
        catch let e as Failure where e.key == .changed {print("PASS rejected stale layout",f.rawValue)}
        do {try DiskFormat.perform(task,on:d);print("PASS",f.rawValue)}
        catch {print("ERROR",error);exit(1)}
    }
}
#endif
