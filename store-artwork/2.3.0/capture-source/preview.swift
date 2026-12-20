import AppKit
import ImageIO
import UniformTypeIdentifiers
let root="/Users/ieb/NekokoLPA/Kasutera/store-artwork/2.3.0"
let w=1000,h=1210
let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.setFillColor(NSColor.white.cgColor);ctx.fill(CGRect(x:0,y:0,width:w,height:h))
NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:false)
for (i,brand) in ["9esim","std"].enumerated(){
 let p=root+"/exports/"+brand+"/01-profiles.png"
 let im=NSImage(contentsOfFile:p)!;let height:CGFloat=1130;let width=height*im.size.width/im.size.height
 im.draw(in:NSRect(x:CGFloat(i)*500+(500-width)/2,y:25,width:width,height:height))
 let s=brand=="std" ? "NekokoLPA" : "9eSIM"
 (s as NSString).draw(at:NSPoint(x:CGFloat(i)*500+25,y:1170),withAttributes:[.font:NSFont.systemFont(ofSize:24,weight:.semibold),.foregroundColor:NSColor(calibratedWhite:0.15,alpha:1)])
}
NSGraphicsContext.restoreGraphicsState()
let dest=CGImageDestinationCreateWithURL(URL(fileURLWithPath:root+"/preview.png") as CFURL,UTType.png.identifier as CFString,1,nil)!
CGImageDestinationAddImage(dest,ctx.makeImage()!,nil);assert(CGImageDestinationFinalize(dest))
print("EXPORTED store-artwork/2.3.0/preview.png")
