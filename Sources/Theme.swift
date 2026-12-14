import SwiftUI

extension Color {
    static let ink = Color(red:0.045,green:0.235,blue:0.215)
    static let emerald = Color(nsColor:NSColor(name:nil) { appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
            ? NSColor(srgbRed:0.4,green:0.81,blue:0.68,alpha:1)
            : NSColor(srgbRed:0.06,green:0.40,blue:0.34,alpha:1)
    })
    static let brass = Color(red:0.76,green:0.56,blue:0.29)
    static let parchment = Color(nsColor:NSColor(name:nil) { appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
            ? NSColor(white:0.105,alpha:1) : NSColor(srgbRed:0.965,green:0.961,blue:0.945,alpha:1)
    })
    static let paper = Color(nsColor:.controlBackgroundColor)
}
extension View {
    func card(_ padding: CGFloat = 18) -> some View {
        self.padding(padding).background(Color.paper,in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(.primary.opacity(0.08)))
    }
    func errors(_ message: Binding<String>) -> some View {
        alert(tr("My Islamic Library","مكتبتي الإسلامية"),isPresented:Binding(get:{!message.wrappedValue.isEmpty},set:{ if !$0 {message.wrappedValue = ""} })) {
            Button(tr("OK","حسنًا")) { message.wrappedValue = "" }
        } message: { Text(message.wrappedValue) }
    }
}
extension Status {
    var color: Color {
        switch self {
        case .completed: return .emerald
        case .reading: return .brass
        case .unread: return .secondary
        case .paused: return .purple
        case .abandoned: return .red
        case .reference: return .blue
        }
    }
}

struct Ornament: View {
    var body: some View {
        Canvas { ctx, size in
            let scale = size.height / 180
            ctx.scaleBy(x:scale,y:scale)
            let width = size.width / scale
            let gold = Color(red:0.95,green:0.82,blue:0.55)
            for i in 0...Int(width / 38) {
                for j in 0...5 {
                    let x = width - CGFloat(i)*38, y = CGFloat(j)*38
                    var star = Path()
                    for k in 0..<16 {
                        let angle = Double(k)*Double.pi/8
                        let r = k.isMultiple(of:2) ? 19.0 : 11.4
                        let p = CGPoint(x:x+r*cos(angle),y:y+r*sin(angle))
                        if k == 0 { star.move(to:p) } else { star.addLine(to:p) }
                    }
                    star.closeSubpath()
                    ctx.stroke(star,with:.color(gold.opacity(0.14 * x/width)),lineWidth:0.8)
                }
            }
            ctx.translateBy(x:width-155,y:0)
            func arch(_ r: CGFloat,_ top: CGFloat) -> Path {
                Path { p in
                    p.move(to:CGPoint(x:-r,y:181))
                    p.addLine(to:CGPoint(x:-r,y:top+r))
                    p.addCurve(to:CGPoint(x:0,y:top),control1:CGPoint(x:-r,y:top+r*0.34),control2:CGPoint(x:-r*0.42,y:top+r*0.29))
                    p.addCurve(to:CGPoint(x:r,y:top+r),control1:CGPoint(x:r*0.42,y:top+r*0.29),control2:CGPoint(x:r,y:top+r*0.34))
                    p.addLine(to:CGPoint(x:r,y:181))
                }
            }
            for n in 0..<3 {
                let path = arch(106-CGFloat(n)*6,9+CGFloat(n)*7)
                ctx.fill(path,with:.color(Color.ink))
                ctx.stroke(path,with:.color(gold.opacity(0.7)),lineWidth:n == 1 ? 2 : 0.7)
            }
            ctx.fill(Path(ellipseIn:CGRect(x:-15,y:45,width:28,height:28)),with:.color(gold))
            ctx.fill(Path(ellipseIn:CGRect(x:-9,y:41,width:25,height:25)),with:.color(.ink))
            for i in [-1.0,1.0] {
                for j in 0..<4 {
                    let x = i * (26 + Double(j)*16)
                    let y = 83 - Double(j%2)*16
                    ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:2.6,height:2.6)),with:.color(gold))
                }
                var side = ctx
                side.scaleBy(x:i,y:1)
                for offset in [15.0,10,5,0] {
                    let page = Path { p in
                        p.move(to:CGPoint(x:0,y:121+offset))
                        p.addQuadCurve(to:CGPoint(x:75,y:94+offset),control:CGPoint(x:28,y:91+offset))
                        p.addLine(to:CGPoint(x:88,y:132+offset))
                        p.addQuadCurve(to:CGPoint(x:0,y:162+offset*0.7),control:CGPoint(x:35,y:125+offset))
                        p.closeSubpath()
                    }
                    side.fill(page,with:.color(offset == 0 ? gold : .ink))
                    side.stroke(page,with:.color(gold),lineWidth:1.4)
                }
                for j in 0..<4 {
                    let y = Double(j)*7
                    let line = Path { p in
                        p.move(to:CGPoint(x:10,y:123+y))
                        p.addQuadCurve(to:CGPoint(x:66+y*0.3,y:102+y),control:CGPoint(x:32,y:103+y))
                    }
                    side.stroke(line,with:.color(.ink.opacity(0.65)),lineWidth:1.1)
                }
            }
        }.accessibilityHidden(true)
    }
}

struct Thumbnail: View {
    let url: URL
    var pixels = 380
    @State private var image: CGImage?
    var body: some View {
        Group {
            if let image { Image(decorative:image,scale:1).resizable().scaledToFit() }
            else { Image(systemName:"photo").foregroundStyle(.secondary) }
        }.task(id:url) {
            let src = url, maxSize = pixels
            let result = await Task.detached(priority:.utility) { Media.thumbnail(src,pixels:maxSize) }.value
            if !Task.isCancelled { image = result }
        }
    }
}
struct Cover: View {
    let book: Book
    let catalog: Catalog
    let media: Media
    var height: CGFloat
    var body: some View {
        let width = height * 0.7
        let colors: [Color] = [.ink,Color(red:0.32,green:0.18,blue:0.17),Color(red:0.15,green:0.23,blue:0.33),Color(red:0.31,green:0.33,blue:0.19)]
        Group {
            if let cover = book.cover {
                Thumbnail(url:media.url(cover.file),pixels:Int(height*2))
            } else {
                let work = catalog.work(book)
                ZStack {
                    colors[Int(book.id.utf8.first ?? 0) % colors.count]
                    Rectangle().strokeBorder(.yellow.opacity(0.5),lineWidth:height/145).padding(height*0.06)
                    VStack(spacing:height*0.075) {
                        Image(systemName:"seal").font(.system(size:height*0.15))
                        if height > 60 {
                            Text(work.arabic.or(work.title)).font(.system(size:height*0.085,weight:.medium,design:.serif))
                                .multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.65).padding(.horizontal,height*0.085)
                        }
                    }.foregroundStyle(Color(red:1,green:0.88,blue:0.66))
                }
            }
        }.frame(width:width,height:height).clipShape(RoundedRectangle(cornerRadius:height*0.02))
            .shadow(color:.black.opacity(0.18),radius:height/38,x:1,y:2)
    }
}

struct Empty: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing:10) {
            Image(systemName:icon).font(.system(size:30,weight:.light)).foregroundStyle(Color.emerald)
            Text(title).font(.title3.bold())
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(24).frame(maxWidth:.infinity)
    }
}
