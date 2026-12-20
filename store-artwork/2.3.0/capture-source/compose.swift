import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Foundation

struct Task: Decodable { let brand:String; let source:String?; let title:String; let subtitle:String; let output:String; let width:Int; let height:Int; let kind:String }
let args=CommandLine.arguments
let tasks=try JSONDecoder().decode([Task].self,from:Data(contentsOf:URL(fileURLWithPath:args[1])))
let root="/Users/ieb/NekokoLPA/Kasutera"
func load(_ path:String)throws->CGImage { guard let source=CGImageSourceCreateWithURL(URL(fileURLWithPath:path) as CFURL,nil),let image=CGImageSourceCreateImageAtIndex(source,0,nil) else {throw NSError(domain:"image",code:1)};return image }
func color(_ rgb:UInt32)->CGColor{CGColor(red:CGFloat((rgb>>16)&255)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)}
for task in tasks {
 let w=CGFloat(task.width),h=CGFloat(task.height)
 let cs=CGColorSpace(name:CGColorSpace.sRGB)!
 let ctx=CGContext(data:nil,width:task.width,height:task.height,bitsPerComponent:8,bytesPerRow:0,space:cs,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
 ctx.setFillColor(color(0xF6FAFF));ctx.fill(CGRect(x:0,y:0,width:w,height:h))
 let background=try load(root+"/store-artwork/2.3.0/generated/"+(task.brand=="9esim" ? "9esim" : "nekokolpa")+"-background.png")
 let factor=max(w/CGFloat(background.width),h/CGFloat(background.height));let bw=CGFloat(background.width)*factor,bh=CGFloat(background.height)*factor
 ctx.draw(background,in:CGRect(x:(w-bw)/2,y:(h-bh)/2,width:bw,height:bh))
 let ns=NSGraphicsContext(cgContext:ctx,flipped:false);NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=ns
 func text(_ value:String,_ x:CGFloat,_ top:CGFloat,_ width:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight,_ hex:UInt32,_ lineHeight:CGFloat=1.05) {
  let para=NSMutableParagraphStyle();para.lineSpacing=size*(lineHeight-1);para.lineBreakMode = .byWordWrapping
  let font=NSFont.systemFont(ofSize:size,weight:weight)
  let rgb=color(hex);let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:NSColor(cgColor:rgb)!, .paragraphStyle:para,.kern:-size*0.025]
  let str=NSAttributedString(string:value,attributes:attrs)
  let bounds=str.boundingRect(with:CGSize(width:width,height:10000),options:[.usesLineFragmentOrigin,.usesFontLeading])
  str.draw(in:CGRect(x:x,y:h-top-ceil(bounds.height),width:width,height:ceil(bounds.height)))
 }
 func draw(_ image:CGImage,_ x:CGFloat,_ top:CGFloat,_ width:CGFloat,_ height:CGFloat){ctx.draw(image,in:CGRect(x:x,y:h-top-height,width:width,height:height))}
 let navy:UInt32=task.brand=="9esim" ? 0x064365:0x102653
 let accent:UInt32=task.brand=="9esim" ? 0x007DA9:0x396BC7
 let logo=try load(root+"/nlpa2/assets/"+(task.brand=="9esim" ? "logo-esim9.png" : "logo-std.png"))
 if task.kind=="feature" {
  if task.brand != "9esim" {
   let colors=[CGColor(gray:1,alpha:0.94),CGColor(gray:1,alpha:0.67),CGColor(gray:1,alpha:0.0)] as CFArray
   let gradient=CGGradient(colorsSpace:cs,colors:colors,locations:[0,0.56,1])!
   ctx.drawLinearGradient(gradient,start:CGPoint(x:0,y:h/2),end:CGPoint(x:w*0.94,y:h/2),options:[])
  }
  // Exact brand assets and type on generated art; no cross-platform UI.
  let logoH:CGFloat=task.brand=="9esim" ? 80:84
  let logoW=logoH*CGFloat(logo.width)/CGFloat(logo.height)
  draw(logo,58,54,logoW,logoH)
  if task.brand != "9esim" {text("NekokoLPA",58+logoW+18,67,600,44,.bold,navy)}
  text(task.title,58,180,820,66,.bold,navy)
  text(task.subtitle,60,355,820,26,.medium,accent)
 } else {
  let scale=w/1290
  let margin=76*scale
  let logoH=85*scale,logoW=logoH*CGFloat(logo.width)/CGFloat(logo.height)
  draw(logo,margin,72*scale,logoW,logoH)
  if task.brand != "9esim" {text("NekokoLPA",margin+logoW+22*scale,85*scale,w-margin*2-logoW,49*scale,.bold,navy)}
  text(task.title,margin,220*scale,w-margin*2,104*scale,.bold,navy)
  text(task.subtitle,margin,466*scale,w-margin*2,37*scale,.medium,accent)
  if let source=task.source {
   let screen=try load(source)
   let areaTop=610*scale
   let maxW=w-190*scale,maxH=h-areaTop-80*scale
   let f=min(maxW/CGFloat(screen.width),maxH/CGFloat(screen.height))
   let sw=CGFloat(screen.width)*f,sh=CGFloat(screen.height)*f
   let x=(w-sw)/2,yTop=areaTop
   let rect=CGRect(x:x-15*scale,y:h-yTop-sh-15*scale,width:sw+30*scale,height:sh+30*scale)
   let rounded=CGPath(roundedRect:rect,cornerWidth:46*scale,cornerHeight:46*scale,transform:nil)
   ctx.saveGState();ctx.setShadow(offset:CGSize(width:0,height:-14*scale),blur:38*scale,color:CGColor(gray:0,alpha:0.19));ctx.setFillColor(color(0xFFFFFF));ctx.addPath(rounded);ctx.fillPath();ctx.restoreGState()
   ctx.saveGState();ctx.addPath(CGPath(roundedRect:CGRect(x:x,y:h-yTop-sh,width:sw,height:sh),cornerWidth:33*scale,cornerHeight:33*scale,transform:nil));ctx.clip();draw(screen,x,yTop,sw,sh);ctx.restoreGState()
  }
 }
 NSGraphicsContext.restoreGraphicsState()
 let image=ctx.makeImage()!;let url=URL(fileURLWithPath:task.output)
 try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
 let destination=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)!
 CGImageDestinationAddImage(destination,image,nil);assert(CGImageDestinationFinalize(destination))
 print("EXPORTED \(task.output) \(task.width)x\(task.height)")
}
