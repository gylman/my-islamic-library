import AppKit

let folder = URL(fileURLWithPath:".build/AppIcon.iconset")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let pixels = size * scale
        let space = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:0,space:space,
                            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let ratio = CGFloat(pixels) / 1024
        ctx.scaleBy(x:ratio,y:ratio)
        ctx.translateBy(x:512,y:1024)
        ctx.scaleBy(x:1,y:-1)
        let frame = CGPath(roundedRect:CGRect(x:-412,y:100,width:824,height:824),cornerWidth:185,cornerHeight:185,transform:nil)
        let deep = CGColor(red:0.02,green:0.18,blue:0.18,alpha:1)
        let jade = CGColor(red:0.1,green:0.46,blue:0.39,alpha:1)
        let gold = CGColor(red:1,green:0.82,blue:0.52,alpha:1)
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-14),blur:24,color:CGColor(gray:0,alpha:0.3))
        ctx.addPath(frame); ctx.setFillColor(deep); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(frame); ctx.clip()
        ctx.drawLinearGradient(CGGradient(colorsSpace:space,colors:[jade,deep] as CFArray,locations:[0,1])!,
                               start:CGPoint(x:-300,y:50),end:CGPoint(x:310,y:930),options:[])
        ctx.setStrokeColor(gold)
        ctx.setLineWidth(16)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.move(to:CGPoint(x:-263,y:445))
        ctx.addCurve(to:CGPoint(x:0,y:195),control1:CGPoint(x:-250,y:295),control2:CGPoint(x:-110,y:276))
        ctx.addCurve(to:CGPoint(x:263,y:445),control1:CGPoint(x:110,y:276),control2:CGPoint(x:250,y:295))
        ctx.strokePath()
        ctx.setFillColor(gold)
        ctx.addArc(center:CGPoint(x:0,y:408),radius:92,startAngle:-1.25,endAngle:0.28,clockwise:true)
        ctx.addQuadCurve(to:CGPoint(x:28,y:320),control:CGPoint(x:-49,y:437))
        ctx.fillPath()
        for sign in [-1.0,1.0] {
            ctx.saveGState()
            ctx.scaleBy(x:sign,y:1)
            ctx.move(to:CGPoint(x:0,y:622))
            ctx.addQuadCurve(to:CGPoint(x:257,y:519),control:CGPoint(x:105,y:528))
            ctx.addLine(to:CGPoint(x:298,y:691))
            ctx.addQuadCurve(to:CGPoint(x:0,y:785),control:CGPoint(x:102,y:694))
            ctx.closePath()
            ctx.setFillColor(CGColor(red:1,green:0.94,blue:0.81,alpha:1))
            ctx.fillPath()
            ctx.setLineWidth(14)
            ctx.move(to:CGPoint(x:0,y:829))
            ctx.addQuadCurve(to:CGPoint(x:332,y:729),control:CGPoint(x:122,y:733))
            ctx.strokePath()
            ctx.restoreGState()
        }
        ctx.setStrokeColor(deep)
        ctx.setLineWidth(14)
        ctx.move(to:CGPoint(x:0,y:622)); ctx.addLine(to:CGPoint(x:0,y:785)); ctx.strokePath()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}

// ICNS stores modern representations as individually tagged PNG chunks.
extension Data {
    mutating func appendLength(_ length: Int) {
        var word = UInt32(length).bigEndian
        Swift.withUnsafeBytes(of:&word) { append(contentsOf:$0) }
    }
}
var chunks = Data()
for (tag,pixels,retina) in [("icp4",16,false),("ic11",16,true),("icp5",32,false),("ic12",32,true),
                            ("ic07",128,false),("ic13",128,true),("ic08",256,false),("ic14",256,true),
                            ("ic09",512,false),("ic10",512,true)] {
    let png = try Data(contentsOf:folder.appendingPathComponent("icon_\(pixels)x\(pixels)" + (retina ? "@2x" : "") + ".png"))
    chunks.append(Data(tag.utf8))
    chunks.appendLength(png.count + 8)
    chunks.append(png)
}
var output = Data("icns".utf8)
output.appendLength(chunks.count + 8)
output.append(chunks)
try output.write(to:URL(fileURLWithPath:"Resources/AppIcon.icns"))
