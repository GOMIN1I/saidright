// Renders assets/brand/social-preview.png (1280×640; on a Retina screen run sips -Z 1280 on it), the image GitHub shows when the
// repository link is shared. Upload it once: Settings → General → Social preview.
//
//   swift scripts/make-social-preview.swift
import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let size = NSSize(width: 1280, height: 640)
let image = NSImage(size: size)
image.lockFocus()

// Background: the app's silk (assets/brand/silk.jpg, rendered in Blender), darker behind the words.
if let silk = NSImage(contentsOf: root.appendingPathComponent("assets/brand/silk.jpg")) {
    let height = size.width * silk.size.height / silk.size.width
    silk.draw(in: NSRect(x: 0, y: (size.height - height) / 2, width: size.width, height: height))
}
NSGradient(colors: [NSColor(srgbRed: 0.04, green: 0.06, blue: 0.15, alpha: 0.78), NSColor(srgbRed: 0.04, green: 0.06, blue: 0.15, alpha: 0.05)])!
    .draw(in: NSRect(origin: .zero, size: size), angle: 0)

if let icon = NSImage(contentsOf: root.appendingPathComponent("assets/brand/app-icon-1024.png")) {
    icon.draw(in: NSRect(x: 66, y: 462, width: 120, height: 120))
}
func draw(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let style = NSMutableParagraphStyle()
    style.lineHeightMultiple = 1.05
    let string = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style])
    // y is the bottom of the text block (AppKit coordinates grow upwards).
    let height = ceil(string.boundingRect(with: NSSize(width: width, height: 1000), options: [.usesLineFragmentOrigin]).height)
    string.draw(with: NSRect(x: x, y: y, width: width, height: height), options: [.usesLineFragmentOrigin])
}
draw("Speak your\nlanguage.\nWrite theirs.", x: 72, y: 150, width: 640, size: 76, weight: .bold, color: .white)
draw("Saidright · free dictation and translation for Mac", x: 76, y: 84, width: 680, size: 25, weight: .medium, color: NSColor(white: 1, alpha: 0.8))

if let tip = NSImage(contentsOf: root.appendingPathComponent("docs/screenshots/readme-card.png")) {
    let width: CGFloat = 590
    let height = width * tip.size.height / tip.size.width
    tip.draw(in: NSRect(x: 660, y: (640 - height) / 2, width: width, height: height))
}
image.unlockFocus()

let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
let out = root.appendingPathComponent("assets/brand/social-preview.png")
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("Wrote \(out.path)")
