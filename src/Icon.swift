// SPDX-License-Identifier: GPL-2.0-or-later
// Build the app's ICNS representations from one transparent master, off-line.
import AppKit
import ImageIO
enum IconError: Error { case badMaster, badRendering, badArguments }
guard CommandLine.arguments.count == 2 || CommandLine.arguments.count == 3 else { throw IconError.badArguments }
let folder = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
let asset = CommandLine.arguments.count == 3 ? URL(fileURLWithPath:CommandLine.arguments[2]) :
    URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("Icon.png")
guard let source = CGImageSourceCreateWithURL(asset as CFURL,nil),
      let master = CGImageSourceCreateImageAtIndex(source,0,nil),
      master.width==master.height, master.width>=1024 else { throw IconError.badMaster }
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
guard try FileManager.default.contentsOfDirectory(atPath:folder.path).isEmpty else { throw IconError.badArguments }
let rgb = CGColorSpace(name:CGColorSpace.sRGB)!
// Place each original at the same optical size on the macOS icon canvas.
let size=master.width
let read=CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
read.draw(master,in:CGRect(x:0,y:0,width:size,height:size))
let rgba=read.data!.assumingMemoryBound(to:UInt8.self)
var x1=size,x2=0,y1=size,y2=0
for y in 0..<size {
    for x in 0..<size where rgba[(size*y+x)*4+3] > 160 {
        x1=min(x1,x);x2=max(x2,x);y1=min(y1,y);y2=max(y2,y)
    }
}
let width=CGFloat(max(x2-x1+1,y2-y1+1))
guard width > 0 else { throw IconError.badMaster }
// Inline 16 and 32 pt representations caused macOS to add a second frame.
// Let Icon Services downsample from these larger paired representations.
for pt in [128,256,512] {
    for scale in 1...2 {
        let w=pt*scale
        let name="icon_\(pt)x\(pt)" + (scale==2 ? "@2x":"") + ".png"
        guard let ctx=CGContext(data:nil,width:w,height:w,bitsPerComponent:8,bytesPerRow:w*4,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {throw IconError.badRendering}
        ctx.interpolationQuality = .high
        // The ICNS tile occupies 824 units of a 1024-unit canvas. Keep all
        // margins transparent, but give the glass a solid backing inside
        // its contour so macOS does not put the artwork on a second tile.
        let span=CGFloat(w)
        let dim=span*824/1024, inset=(span-dim)/2
        let tile=CGRect(x:inset,y:inset,width:dim,height:dim)
        let radius=dim*0.225
        ctx.addPath(CGPath(roundedRect:tile,cornerWidth:radius,cornerHeight:radius,transform:nil))
        ctx.clip()
        ctx.setFillColor(red:0.874,green:0.924,blue:0.988,alpha:1)
        ctx.fill(tile)
        let sourceScale=dim/width
        let ox=span*0.5-sourceScale*CGFloat(x1+x2+1)/2
        let oy=span*0.5-sourceScale*(CGFloat(size)-CGFloat(y1+y2+1)/2)
        ctx.draw(master,in:CGRect(x:ox,y:oy,width:sourceScale*CGFloat(size),height:sourceScale*CGFloat(size)))
        guard let img=ctx.makeImage(),let png=NSBitmapImageRep(cgImage:img).representation(using:.png,properties:[:]) else {throw IconError.badRendering}
        try png.write(to:folder.appendingPathComponent(name),options:.atomic)
    }
}
