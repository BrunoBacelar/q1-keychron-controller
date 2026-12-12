import SwiftUI
struct KeyRect { let x: Double; let y: Double; let w: Double; let h: Double }
struct KeyboardPreview: View {
    let lighting: Lighting
    let connected: Bool
    var animate: Bool = true
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body: some View {
        VStack(spacing: 6) {
            TimelineView(.animation(minimumInterval: 1.0/18, paused: !animate || reduceMotion || lighting.effect <= 1 || !connected)) { timeline in
                Canvas { context, size in
                    let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                    let unit = min(size.width/16.2, size.height/6.6)
                    let origin = CGPoint(x: (size.width - unit*16.2)/2, y: 0)
                    for (index,key) in Self.keys.enumerated() {
                        let rect = CGRect(x: origin.x+key.x*unit, y:key.y*unit, width:key.w*unit-2.4,height:key.h*unit-2.4)
                        let c = previewColor(index:index,x:key.x,y:key.y,time:time)
                        let path = Path(roundedRect:rect,cornerRadius:2.6)
                        context.fill(path,with:.color(c.opacity(0.38)))
                        context.stroke(path,with:.color(c.opacity(0.75)),lineWidth:0.7)
                        context.fill(Path(roundedRect:rect.insetBy(dx:2.2,dy:2.2),cornerRadius:1.4),with:.color(c.opacity(0.28)))
                    }
                    let knob = CGRect(x: origin.x+15.35*unit,y:0,width:unit*0.75,height:unit*0.75)
                    context.stroke(Path(ellipseIn:knob),with:.color(Color.secondary.opacity(0.4)),lineWidth:1.2)
                }
            }
            Text("Pré-visualização ilustrativa").font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.70))
        }
    }
    func previewColor(index:Int,x:Double,y:Double,time:Double)->Color {
        guard connected, lighting.effect != 0 else { return .gray.opacity(0.35) }
        let t = time*(0.12+Double(lighting.speed)/255*0.85)
        var hue=Double(lighting.hue)/255, saturation=Double(lighting.saturation)/255
        var level=0.18+Double(lighting.brightness)/255*0.82
        let radius=hypot(x-7.5,(y-3)*1.4),angle=atan2(y-3,x-7.5)
        switch lighting.effect {
        case 2: level *= 0.25+0.75*(sin(t*3)+1)/2
        case 3: level *= 0.25+0.75*(sin(angle*2-radius+t*3)+1)/2
        case 4: hue=t*0.15
        case 5: hue=x/16+t*0.15
        case 6: hue=y/6+t*0.15
        case 7: hue=(x+abs(y-3))/13+t*0.15
        case 8: hue=radius/8-t*0.16
        case 9: hue=abs(sin(radius/4))+t*0.15
        case 10: hue=angle/(2*Double.pi)+t*0.2
        case 11: hue=angle/(2*Double.pi)+radius/8+t*0.2
        case 12: level *= 0.2+0.8*pow(abs(sin(angle-t*2)),8)
        case 13: hue=angle/(2*Double.pi)+t*0.2
        case 14: hue=Double(index)*0.618;level *= 0.2+0.8*pow((sin(Double(index)*17+t*3)+1)/2,4)
        case 15: hue=x/16;level *= 0.15+0.85*pow((sin(y-x*2+t*5)+1)/2,5)
        case 16: hue=0.14*(sin(x+y+t)+1)/2;level *= 0.4+0.6*(sin(x*0.9-y+t)+1)/2
        case 17: hue=0.33;saturation=0.9;level *= 0.12+0.88*pow((sin(y*1.6-x*5+t*4)+1)/2,6)
        case 18,19,20: level *= 0.16+0.84*pow((sin(radius*1.5-t*4)+1)/2,4)
        case 21: hue=radius/6+t*0.16;level *= 0.18+0.82*pow((sin(radius-t*4)+1)/2,4)
        case 22: level *= 0.18+0.82*pow((sin(radius-t*4)+1)/2,4)
        default: break
        }
        hue -= floor(hue)
        return Color(hue:hue,saturation:saturation,brightness:level)
    }
    static let keys: [KeyRect] = [
        KeyRect(x: 0, y: 0, w: 1, h: 1),
        KeyRect(x: 1.25, y: 0, w: 1, h: 1),
        KeyRect(x: 2.25, y: 0, w: 1, h: 1),
        KeyRect(x: 3.25, y: 0, w: 1, h: 1),
        KeyRect(x: 4.25, y: 0, w: 1, h: 1),
        KeyRect(x: 5.5, y: 0, w: 1, h: 1),
        KeyRect(x: 6.5, y: 0, w: 1, h: 1),
        KeyRect(x: 7.5, y: 0, w: 1, h: 1),
        KeyRect(x: 8.5, y: 0, w: 1, h: 1),
        KeyRect(x: 9.75, y: 0, w: 1, h: 1),
        KeyRect(x: 10.75, y: 0, w: 1, h: 1),
        KeyRect(x: 11.75, y: 0, w: 1, h: 1),
        KeyRect(x: 12.75, y: 0, w: 1, h: 1),
        KeyRect(x: 14, y: 0, w: 1, h: 1),
        KeyRect(x: 15.25, y: 0, w: 1, h: 1),
        KeyRect(x: 0, y: 1.25, w: 1, h: 1),
        KeyRect(x: 1, y: 1.25, w: 1, h: 1),
        KeyRect(x: 2, y: 1.25, w: 1, h: 1),
        KeyRect(x: 3, y: 1.25, w: 1, h: 1),
        KeyRect(x: 4, y: 1.25, w: 1, h: 1),
        KeyRect(x: 5, y: 1.25, w: 1, h: 1),
        KeyRect(x: 6, y: 1.25, w: 1, h: 1),
        KeyRect(x: 7, y: 1.25, w: 1, h: 1),
        KeyRect(x: 8, y: 1.25, w: 1, h: 1),
        KeyRect(x: 9, y: 1.25, w: 1, h: 1),
        KeyRect(x: 10, y: 1.25, w: 1, h: 1),
        KeyRect(x: 11, y: 1.25, w: 1, h: 1),
        KeyRect(x: 12, y: 1.25, w: 1, h: 1),
        KeyRect(x: 13, y: 1.25, w: 2, h: 1),
        KeyRect(x: 15.25, y: 1.25, w: 1, h: 1),
        KeyRect(x: 0, y: 2.25, w: 1.5, h: 1),
        KeyRect(x: 1.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 2.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 3.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 4.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 5.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 6.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 7.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 8.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 9.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 10.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 11.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 12.5, y: 2.25, w: 1, h: 1),
        KeyRect(x: 13.5, y: 2.25, w: 1.5, h: 1),
        KeyRect(x: 15.25, y: 2.25, w: 1, h: 1),
        KeyRect(x: 0, y: 3.25, w: 1.75, h: 1),
        KeyRect(x: 1.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 2.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 3.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 4.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 5.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 6.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 7.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 8.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 9.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 10.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 11.75, y: 3.25, w: 1, h: 1),
        KeyRect(x: 12.75, y: 3.25, w: 2.25, h: 1),
        KeyRect(x: 15.25, y: 3.25, w: 1, h: 1),
        KeyRect(x: 0, y: 4.25, w: 1.25, h: 1),
        KeyRect(x: 1.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 2.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 3.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 4.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 5.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 6.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 7.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 8.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 9.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 10.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 11.25, y: 4.25, w: 1, h: 1),
        KeyRect(x: 12.25, y: 4.25, w: 1.75, h: 1),
        KeyRect(x: 14.25, y: 4.5, w: 1, h: 1),
        KeyRect(x: 0, y: 5.25, w: 1.25, h: 1),
        KeyRect(x: 1.25, y: 5.25, w: 1.25, h: 1),
        KeyRect(x: 2.5, y: 5.25, w: 1.25, h: 1),
        KeyRect(x: 3.75, y: 5.25, w: 6.25, h: 1),
        KeyRect(x: 10, y: 5.25, w: 1, h: 1),
        KeyRect(x: 11, y: 5.25, w: 1, h: 1),
        KeyRect(x: 12, y: 5.25, w: 1, h: 1),
        KeyRect(x: 13.25, y: 5.5, w: 1, h: 1),
        KeyRect(x: 14.25, y: 5.5, w: 1, h: 1),
        KeyRect(x: 15.25, y: 5.5, w: 1, h: 1)
    ]
}
