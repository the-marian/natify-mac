#!/usr/bin/env swift  //  // Generates Resources/dmg-background.png — the background image create-dmg draws  // behind the positioned icons in the installer window (create-dmg itself does  // not draw the arrow). It paints a soft gradient, a heading, and an arrow  // pointing from the app icon toward the Applications drop link.  //  // The layout here must match the --icon / --app-drop-link coordinates in  // build.sh: a 600x400 pt window with the app icon centered at x=150 and the  // Applications drop link at x=450, both at y=200 measured from the top. The two  // 100pt icons therefore span x=100..200 and x=400..500, leaving the gap  // x=200..400 (centered on x=300) for the arrow.  //  // Run once and commit the output:  swift make-dmg-background.swift  //  // The PNG is emitted at 2x pixel density (1200x800 px tagged 144 DPI) so it  // stays crisp on Retina displays while still presenting as a 600x400 pt window.

import AppKit
import Foundation

let width: CGFloat = 600
let height: CGFloat = 400
let scale: CGFloat = 2

guard
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(width * scale),
        pixelsHigh: Int(height * scale),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )
else {
    fatalError("could not allocate bitmap")
}
// Setting the logical size to 600x400 while the pixel buffer is 1200x800 does two
// things: (1) the PNG is written at 144 DPI (1200 px / (600 pt / 72)) so Finder
// draws it at 600x400 pt and Retina recipients get a crisp background, and
// (2) NSGraphicsContext(bitmapImageRep:) derives a 2x CTM from this size, so all
// drawing below is in 600x400 *points* and maps onto the 2x pixel buffer. (Do NOT
// add an explicit scaleBy(2) on top of this — that double-scales and throws the
// arrow off the top-right corner of the image.)
rep.size = NSSize(width: width, height: height)

guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
    fatalError("could not create graphics context")
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ctx

// CoreGraphics origin is bottom-left; Finder/icon coordinates are top-left. This
// converts a "from the top" y into the bottom-left space we draw in.
func fromTop(_ y: CGFloat) -> CGFloat { height - y }

// Background — a soft vertical gradient, lighter at the top.
let bg = NSGradient(
    starting: NSColor(calibratedWhite: 1.00, alpha: 1),
    ending: NSColor(calibratedWhite: 0.75, alpha: 1)
)!
bg.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

// Heading, centered horizontally, sitting above the icon row (icons span the top
// 150..250, with their name labels just below).
let title = "Drag Natify to your Applications folder"
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 17, weight: .medium),
    .foregroundColor: NSColor(calibratedWhite: 0.30, alpha: 1),
]
let titleSize = (title as NSString).size(withAttributes: titleAttrs)
(title as NSString).draw(
    at: NSPoint(x: (width - titleSize.width) / 2, y: fromTop(70) - titleSize.height / 2),
    withAttributes: titleAttrs
)

// Arrow centered in the gap between the icons (window midpoint x=300), nudged a
// little below the icons' vertical center (y=200 from the top). A thin curve that
// bows downward like a scooping drag gesture, with a light chevron head pointing
// toward the Applications drop link. The head is aligned to the curve's tangent
// so it always sits flush.
let arrowY = fromTop(260)
let arrowColor = NSColor(calibratedRed: 0.42, green: 0.49, blue: 0.60, alpha: 1)
let positionAdjustment: CGFloat = 1
arrowColor.setStroke()

let lineWidth: CGFloat = 3.5
let p0 = NSPoint(x: 210 - positionAdjustment, y: arrowY + 5)
let c1 = NSPoint(x: 270 - positionAdjustment, y: arrowY - 30)
let c2 = NSPoint(x: 330 - positionAdjustment, y: arrowY - 30)
let p3 = NSPoint(x: 372 - positionAdjustment, y: arrowY + 5)

let curve = NSBezierPath()
curve.lineWidth = lineWidth
curve.lineCapStyle = .round
curve.lineJoinStyle = .round
curve.move(to: p0)
curve.curve(to: p3, controlPoint1: c1, controlPoint2: c2)
curve.stroke()

// Chevron head: rotate the curve's reverse tangent (3*(p3-c2), so just p3-c2) by
// ±headAngle to get the two wings, keeping the head flush with the curve.
let tx = p3.x - c2.x
let ty = p3.y - c2.y
let tlen = (tx * tx + ty * ty).squareRoot()
let ux = tx / tlen
let uy = ty / tlen
let headLen: CGFloat = 15
let headAngle = CGFloat.pi / 7  // ~25.7°
let cosA = cos(headAngle)
let sinA = sin(headAngle)
let bx = -ux
let by = -uy  // reverse tangent
let w1 = NSPoint(
    x: p3.x + headLen * (bx * cosA - by * sinA),
    y: p3.y + headLen * (bx * sinA + by * cosA))
let w2 = NSPoint(
    x: p3.x + headLen * (bx * cosA + by * sinA),
    y: p3.y + headLen * (-bx * sinA + by * cosA))

let head = NSBezierPath()
head.lineWidth = lineWidth
head.lineCapStyle = .round
head.lineJoinStyle = .round
head.move(to: w1)
head.line(to: p3)
head.line(to: w2)
head.stroke()

NSGraphicsContext.restoreGraphicsState()

guard let data = rep.representation(using: .png, properties: [:]) else {
    fatalError("could not encode PNG")
}

let outURL = URL(fileURLWithPath: "Resources/dmg-background.png")
do {
    try data.write(to: outURL)
    print("Wrote \(outURL.path) (\(Int(width * scale))x\(Int(height * scale)) px @ 144 DPI)")
} catch {
    fatalError("write failed: \(error)")
}
