// Compare the actual two-page print with its three numbered JPEGs after
// testStill23PrintThree. This test uses the default single + pair layout.
import Foundation
import CoreGraphics
import ImageIO

let root = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
func picture(_ name:String) -> CGImage {
    let source = CGImageSourceCreateWithURL(root.appendingPathComponent(name) as CFURL,nil)!
    precondition(CGImageSourceGetStatus(source) == .statusComplete)
    let options = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                   kCGImageSourceThumbnailMaxPixelSize:1200,
                   kCGImageSourceCreateThumbnailWithTransform:true] as [CFString:Any]
    return CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)!
}
let images = (1...3).map { picture(String(format:"%03d.jpg",$0)) }
let sheet = picture("Contact.jpg")
precondition(sheet.width > 100 && sheet.height > 100)
let pdf = CGPDFDocument(root.appendingPathComponent("Still.pdf") as CFURL)!
precondition(pdf.numberOfPages == 2)

func pixels(_ draw:(CGContext) -> Void) -> [UInt8] {
    let context = CGContext(data:nil,width:450,height:300,bitsPerComponent:8,bytesPerRow:450*4,
                            space:CGColorSpace(name:CGColorSpace.sRGB)!,
                            bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.interpolationQuality = .high
    context.scaleBy(x:0.5,y:0.5)
    draw(context)
    return Array(UnsafeBufferPointer(start:context.data!.assumingMemoryBound(to:UInt8.self),count:450*300*4))
}
let margin:CGFloat = 900 * 0.039
let boxes = [CGRect(x:0,y:0,width:900,height:600),
             CGRect(x:margin,y:margin,width:450-2*margin,height:600-2*margin),
             CGRect(x:450+margin,y:margin,width:450-2*margin,height:600-2*margin)]
func difference(_ actual:[UInt8], _ reference:[UInt8], box:CGRect) -> Double {
    var diff = 0, count = 0
    for y in Int(box.minY/2)+2..<Int(box.maxY/2)-2 {
        for x in Int(box.minX/2)+2..<Int(box.maxX/2)-2 {
            let start = (y*450+x)*4
            for i in start..<(start+3) { diff += abs(Int(actual[i])-Int(reference[i])) }
            count += 3
        }
    }
    return Double(diff)/Double(count)
}
for (index,box) in boxes.enumerated() {
    let actual = pixels { $0.drawPDFPage(pdf.page(at:index == 0 ? 1:2)!) }
    let errors = images.map { image -> Double in
        let expected = pixels { ctx in
            ctx.setFillColor(gray:0.965,alpha:1)
            ctx.fill(CGRect(x:0,y:0,width:900,height:600))
            let w = CGFloat(image.width), h = CGFloat(image.height)
            let scale = min(box.width/w,box.height/h)
            ctx.draw(image,in:CGRect(x:box.midX-w*scale/2,y:box.midY-h*scale/2,width:w*scale,height:h*scale))
        }
        return difference(actual,expected,box:box)
    }
    print("Print \(index+1) mean RGB differences", errors)
    precondition(errors[index] < 12 && errors.firstIndex(of:errors.min()!) == index)
}
print("PASS: three decoded JPEGs match the three PDF positions, contact sheet decoded.")
