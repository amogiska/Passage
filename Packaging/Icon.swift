// Rebuild the editable artwork with bash Packaging/icon.sh.
import AppKit

let image = NSImage(size: NSSize(width:1024,height:1024))
image.lockFocus()
let plate = NSBezierPath(roundedRect:NSRect(x:80,y:80,width:864,height:864),xRadius:196,yRadius:196)
func rgb(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat) -> NSColor {
    NSColor(srgbRed:r/255,green:g/255,blue:b/255,alpha:1)
}
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowBlurRadius=24
shadow.shadowOffset=NSSize(width:0,height:-11)
shadow.shadowColor=NSColor.black.withAlphaComponent(0.36)
shadow.set()
rgb(21,27,54).setFill()
plate.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(starting:rgb(14,19,41),ending:rgb(54,72,127))!.draw(in:plate,angle:78)
NSColor.white.withAlphaComponent(0.13).setStroke()
plate.lineWidth=3
plate.stroke()
for side in [-1.0,1.0] {
    func point(_ x:Double,_ y:Double)->NSPoint { NSPoint(x:512+side*x,y:y) }
    for layer in [0,1] {
        let p=NSBezierPath()
        let dy=Double(layer)*36
        let edge=layer==0 ? 313.0 : 282.0
        p.move(to:point(13,257+dy))
        p.curve(to:point(edge,333+dy),controlPoint1:point(87,311+dy),controlPoint2:point(197,335+dy))
        p.line(to:point(edge,521+dy))
        p.curve(to:point(13,455+dy),controlPoint1:point(189,528+dy),controlPoint2:point(88,505+dy))
        p.close()
        let color = layer == 0 ? rgb(134,165,220) : rgb(249,249,255)
        color.setFill()
        color.setStroke()
        p.lineJoinStyle = .round
        p.lineWidth=14
        p.fill()
        p.stroke()
    }
}
for (i,h) in [74.0,156,258,130,192,104,58].enumerated() {
    let x = 512.0+Double(i-3)*68
    let y = 670.0-Double(abs(i-3))*4
    let bar=NSBezierPath(roundedRect:NSRect(x:x-21,y:y-h/2,width:42,height:h),xRadius:21,yRadius:21)
    NSGradient(starting:rgb(255,175,50),ending:rgb(255,236,118))!.draw(in:bar,angle:90)
}
image.unlockFocus()
let bitmap=NSBitmapImageRep(data:image.tiffRepresentation!)!
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Assets/Passage.png"))
