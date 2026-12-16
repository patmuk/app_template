// The app's icon and the launch screens, from the design sources in assets/icon/.
// Usage, from the repo root: cargo xtask render-icon [previewDir]
// (runs `swift xtask/icon/make_icon.swift [previewDir]`)
// Reads the mark from assets/icon/app_icon.svg and writes the web exports
// assets/icon/for_web/AppIcon-light.svg, AppIcon-dark.svg and the iOS / macOS app icon as an
// Icon Composer document whose layers get Liquid Glass from the system; reads
// assets/icon/splash.svg and writes the launch screens' assets (see `MARK: - The splash`) –
// all generated: change the SVGs or this script, never the output; tweaks made in Icon
// Composer are overwritten by the next run. With previewDir, ictool renders every rendition
// of the icon there. The template's design is a placeholder: an app replaces the SVGs and
// the colours below (README → the app icon and the launch screens).

import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appending(path: "../..")
    .standardizedFileURL
let source = repoRoot.appending(path: "assets/icon/app_icon.svg")
/// The web exports, for the web projects to take from.
let webDir = repoRoot.appending(path: "assets/icon/for_web")
let previewDir = CommandLine.arguments.dropFirst().first
let fm = FileManager.default
/// What the run wrote, told at its end.
var written: [String] = []

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make_icon: \(message)\n".utf8))
    exit(1)
}

// MARK: - Colours

/// Icon Composer's colour notation for an sRGB hex colour.
func srgb(_ hex: UInt32) -> String {
    let c = [(hex >> 16) & 0xFF, (hex >> 8) & 0xFF, hex & 0xFF].map { Double($0) / 255 }
    return String(format: "srgb:%.5f,%.5f,%.5f,1.00000", c[0], c[1], c[2])
}

let paperHex: UInt32 = 0xF2F2F7  // the light icon background
let nightHex: UInt32 = 0x1C1C1E  // the dark icon background
/// `#RRGGBB` for SVG.
func css(_ hex: UInt32) -> String { String(format: "#%06X", hex) }
/// The mark's colour in the source SVG; the layers swap it per appearance.
let sourceInk = "#AEAEB2"
let inkOnLight = "#48484A"  // the mark on the light background
let inkOnDark = "#AEAEB2"  // the mark on the dark background

// MARK: - Layers from the source SVG

let svg: XMLDocument
do {
    svg = try XMLDocument(contentsOf: source, options: [.nodePreserveAll])
} catch {
    fail("cannot read \(source.path): \(error)")
}
guard let root = svg.rootElement(),
    let mark = root.elements(forName: "g").first(where: { $0.attribute(forName: "transform") != nil }),
    let markTransform = mark.attribute(forName: "transform")?.stringValue
else { fail("no transformed <g> (the mark) in \(source.lastPathComponent)") }
guard (try? String(contentsOf: source, encoding: .utf8))?.contains(sourceInk) == true else {
    fail("the mark's colour \(sourceInk) is not in \(source.lastPathComponent)")
}

func attr(_ e: XMLElement, _ name: String) -> String? { e.attribute(forName: name)?.stringValue }
func number(_ e: XMLElement, _ name: String, default fallback: CGFloat? = nil) -> CGFloat {
    guard let v = attr(e, name).flatMap(Double.init) else {
        guard let fallback else { fail("<\(e.name ?? "?")> needs a numeric \(name)") }
        return fallback
    }
    return CGFloat(v)
}

/// A path's geometry – a stroked path's centre line, a filled path's outline; absolute
/// `M`, `L`, `Q`, `T`, circular `A` and `Z` only, anything else fails.
func centreLine(_ d: String) -> CGPath {
    let tokens = d.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
    let path = CGMutablePath()
    var i = 0
    var control = CGPoint.zero
    func numbers(_ n: Int) -> [CGFloat] {
        let slice = tokens.dropFirst(i + 1).prefix(n).compactMap(Double.init).map { CGFloat($0) }
        guard slice.count == n else { fail("path: \(tokens[i]) needs \(n) numbers in \"\(d)\"") }
        return slice
    }
    while i < tokens.count {
        switch tokens[i] {
        case "M":
            let p = numbers(2)
            path.move(to: CGPoint(x: p[0], y: p[1]))
            control = path.currentPoint
            i += 3
        case "L":
            let p = numbers(2)
            path.addLine(to: CGPoint(x: p[0], y: p[1]))
            control = path.currentPoint
            i += 3
        case "Q":
            let p = numbers(4)
            control = CGPoint(x: p[0], y: p[1])
            path.addQuadCurve(to: CGPoint(x: p[2], y: p[3]), control: control)
            i += 5
        case "T":
            let p = numbers(2)
            let current = path.currentPoint
            control = CGPoint(x: 2 * current.x - control.x, y: 2 * current.y - control.y)
            path.addQuadCurve(to: CGPoint(x: p[0], y: p[1]), control: control)
            i += 3
        case "A":
            let p = numbers(7)
            addArc(
                to: path, radii: (p[0], p[1]), rotation: p[2], large: p[3] != 0, sweep: p[4] != 0,
                end: CGPoint(x: p[5], y: p[6]), in: d)
            control = path.currentPoint
            i += 8
        case "Z":
            path.closeSubpath()
            control = path.currentPoint
            i += 1
        default:
            fail("path: unsupported command \(tokens[i]) in \"\(d)\" (absolute M, L, Q, T, A, Z only)")
        }
    }
    return path
}

/// SVG's endpoint arc (`A`) from the path's current point, circular and unrotated only
/// (SVG 1.1, F.6.5: the centre from the endpoints, the radius and the flags).
func addArc(
    to path: CGMutablePath, radii: (CGFloat, CGFloat), rotation: CGFloat, large: Bool, sweep: Bool,
    end: CGPoint, in d: String
) {
    guard radii.0 == radii.1, rotation == 0 else {
        fail("path: only circular, unrotated arcs in \"\(d)\"")
    }
    let r = radii.0
    let start = path.currentPoint
    let x1 = (start.x - end.x) / 2
    let y1 = (start.y - end.y) / 2
    let sign: CGFloat = large != sweep ? 1 : -1
    let squared = x1 * x1 + y1 * y1
    let coefficient = sign * (max(0, (r * r - squared) / squared)).squareRoot()
    let centre = CGPoint(
        x: coefficient * y1 + (start.x + end.x) / 2, y: -coefficient * x1 + (start.y + end.y) / 2)
    let from = atan2(start.y - centre.y, start.x - centre.x)
    var delta = atan2(end.y - centre.y, end.x - centre.x) - from
    if sweep && delta < 0 { delta += 2 * .pi }
    if !sweep && delta > 0 { delta -= 2 * .pi }
    // The radius may be too small for the endpoints: SVG scales it up to half the chord.
    let radius = max(r, squared.squareRoot())
    path.addArc(
        center: centre, radius: radius, startAngle: from, endAngle: from + delta, clockwise: delta < 0)
}

/// SVG path data for a CGPath.
func pathData(_ path: CGPath) -> String {
    func n(_ v: CGFloat) -> String { String(format: "%.3f", v) }
    var d: [String] = []
    path.applyWithBlock { element in
        let p = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint: d.append("M\(n(p[0].x)) \(n(p[0].y))")
        case .addLineToPoint: d.append("L\(n(p[0].x)) \(n(p[0].y))")
        case .addQuadCurveToPoint: d.append("Q\(n(p[0].x)) \(n(p[0].y)) \(n(p[1].x)) \(n(p[1].y))")
        case .addCurveToPoint:
            d.append("C\(n(p[0].x)) \(n(p[0].y)) \(n(p[1].x)) \(n(p[1].y)) \(n(p[2].x)) \(n(p[2].y))")
        case .closeSubpath: d.append("Z")
        @unknown default: break
        }
    }
    return d.joined()
}

/// `clipPath` ids → their rect, from the `<defs>` anywhere in `e`.
func clipRects(in e: XMLElement) -> [String: CGPath] {
    let children = (e.children ?? []).compactMap { $0 as? XMLElement }
    let own: [(String, CGPath)] =
        (e.elements(forName: "defs").first?.elements(forName: "clipPath") ?? [])
        .map { clip in
            guard let id = attr(clip, "id"), let r = clip.elements(forName: "rect").first else {
                fail("a clipPath needs an id and one <rect>")
            }
            let rect = CGRect(
                x: number(r, "x", default: 0), y: number(r, "y", default: 0),
                width: number(r, "width"), height: number(r, "height"))
            return (id, CGPath(rect: rect, transform: nil))
        }
    return children.filter { $0.name == "g" }.map(clipRects(in:)).reduce(
        Dictionary(uniqueKeysWithValues: own)
    ) { $0.merging($1) { first, _ in first } }
}
let clips = clipRects(in: mark)

/// The styles a `<g>` hands to its shapes, over those it inherited.
func styles(of g: XMLElement, over inherited: [String: String]) -> [String: String] {
    var styles = inherited
    for name in ["stroke", "stroke-width", "stroke-linecap", "fill"] {
        styles[name] = attr(g, name) ?? styles[name]
    }
    return styles
}

/// One shape of the mark as SVG markup filled with the source ink. Apple's icon renderers
/// disagree on strokes – generation 26 fills a stroked ring when a layer is re-coloured,
/// Icon Composer 1.x (Xcode 26) draws an open stroke as a band and its flattener gives a
/// clipped ring an octagonal edge – so every stroke goes in as the filled outline of itself
/// (same width and caps, its clip applied); fill-only shapes pass as they are.
func shape(_ e: XMLElement, inherited: [String: String]) -> String {
    func style(_ name: String) -> String? { attr(e, name) ?? inherited[name] }
    guard let stroke = style("stroke"), stroke != "none" else {
        guard style("fill") == sourceInk else {
            fail("<\(e.name ?? "?")> is neither stroked nor in \(sourceInk)")
        }
        return (e.copy() as! XMLElement).xmlString
    }
    guard stroke == sourceInk else { fail("<\(e.name ?? "?")> stroke \(stroke) is not \(sourceInk)") }
    return "<path fill=\"\(sourceInk)\" d=\"\(pathData(outline(e, inherited: inherited, clips: clips)))\"/>"
}

/// One shape's filled area: a fill-only path as it is, a stroke as the filled outline of
/// itself (same width and caps, its clip applied).
func outline(_ e: XMLElement, inherited: [String: String], clips: [String: CGPath]) -> CGPath {
    func style(_ name: String) -> String? { attr(e, name) ?? inherited[name] }
    guard (style("stroke").map { $0 != "none" }) == true else {
        guard e.name == "path" else { fail("filled <\(e.name ?? "?")>: only filled paths") }
        return centreLine(attr(e, "d") ?? "")
    }
    let centre: CGPath
    switch e.name {
    case "circle":
        let r = number(e, "r")
        centre = CGPath(
            ellipseIn: CGRect(x: number(e, "cx") - r, y: number(e, "cy") - r, width: 2 * r, height: 2 * r),
            transform: nil)
    case "line":
        let p = CGMutablePath()
        p.move(to: CGPoint(x: number(e, "x1"), y: number(e, "y1")))
        p.addLine(to: CGPoint(x: number(e, "x2"), y: number(e, "y2")))
        centre = p
    case "path":
        centre = centreLine(attr(e, "d") ?? "")
    default:
        fail("unsupported stroked element <\(e.name ?? "?")>")
    }
    guard let width = style("stroke-width").flatMap(Double.init) else {
        fail("<\(e.name ?? "?")> needs a stroke-width")
    }
    let cap: CGLineCap = style("stroke-linecap") == "round" ? .round : .butt
    let filled = centre.copy(strokingWithWidth: CGFloat(width), lineCap: cap, lineJoin: .round, miterLimit: 10)
    guard let clipRef = attr(e, "clip-path") else { return filled }
    let id = clipRef.replacingOccurrences(of: "url(#", with: "").replacingOccurrences(of: ")", with: "")
    guard let clip = clips[id] else { fail("unknown clip-path \(clipRef)") }
    return filled.intersection(clip)
}

/// The shapes under `parent` in document order.
func shapes(of parent: XMLElement, inherited: [String: String]) -> [String] {
    (parent.children ?? []).compactMap { $0 as? XMLElement }.flatMap { e -> [String] in
        switch e.name {
        case "defs": return []
        case "g": return shapes(of: e, inherited: styles(of: e, over: inherited))
        default: return [shape(e, inherited: inherited)]
        }
    }
}

/// A layer: the source's canvas and mark transform around the given shapes.
func layer(_ body: [String]) -> String {
    let size = ["viewBox", "width", "height"].compactMap { name in
        attr(root, name).map { "\(name)=\"\($0)\"" }
    }
    return """
        <svg xmlns="http://www.w3.org/2000/svg" \(size.joined(separator: " "))>
        <g transform="\(markTransform)">
        \(body.joined(separator: "\n"))
        </g>
        </svg>

        """
}

/// The icon's layers, front to back: each `<g id="…">` of the mark is one, named by its id;
/// SVG paints the later ones over the earlier.
let groups: [(name: String, svg: String)] = {
    let parts = (mark.children ?? []).compactMap { $0 as? XMLElement }.filter { $0.name != "defs" }
    guard !parts.isEmpty, parts.allSatisfy({ $0.name == "g" && attr($0, "id") != nil }) else {
        fail("the mark's parts are <g id=\"…\">, one per icon layer, in \(source.lastPathComponent)")
    }
    let markStyles = styles(of: mark, over: [:])
    return parts.reversed().map { part in
        (attr(part, "id")!, layer(shapes(of: part, inherited: styles(of: part, over: markStyles))))
    }
}()

func inked(_ svg: String, _ ink: String) -> String {
    svg.replacingOccurrences(of: sourceInk, with: ink)
}
// >>> shell:swift_ui

// MARK: - Icon Composer document

/// Each layer is one SVG per appearance with its ink baked in, not re-coloured by a layer
/// fill (see `shape`).
let iconDoc = repoRoot.appending(path: "shells/shell_swift_ui/MyApp/AppIcon.icon")
let iconJSON: [String: Any] = [
    "fill-specializations": [
        ["value": ["solid": srgb(paperHex)]],
        ["appearance": "dark", "value": ["solid": srgb(nightHex)]],
    ],
    "groups": groups.map { g -> [String: Any] in
        [
            "name": g.name,
            "layers": [
                [
                    // no plain "image-name": it would win over the specializations
                    "name": g.name,
                    "image-name-specializations": [
                        ["value": "\(g.name).svg"],
                        ["appearance": "dark", "value": "\(g.name)-dark.svg"],
                    ],
                ]
            ],
            "shadow": ["kind": "neutral", "opacity": 0.5],
            "specular": true,
            "translucency": ["enabled": false, "value": 0.5],
        ]
    },
    "supported-platforms": ["squares": "shared"],
]

try? fm.removeItem(at: iconDoc)
do {
    try fm.createDirectory(at: iconDoc.appending(path: "Assets"), withIntermediateDirectories: true)
    for g in groups {
        try inked(g.svg, inkOnLight).write(
            to: iconDoc.appending(path: "Assets/\(g.name).svg"), atomically: true, encoding: .utf8)
        try inked(g.svg, inkOnDark).write(
            to: iconDoc.appending(path: "Assets/\(g.name)-dark.svg"), atomically: true, encoding: .utf8)
    }
    let json = try JSONSerialization.data(withJSONObject: iconJSON, options: [.prettyPrinted, .sortedKeys])
    try json.write(to: iconDoc.appending(path: "icon.json"))
} catch {
    fail("cannot write \(iconDoc.path): \(error)")
}
written.append(iconDoc.path)
// <<< shell:swift_ui

// MARK: - Flat SVGs for the web

// The source's mark with plain strokes (browsers and resvg draw them right) on the
// background, one file per appearance: resvg skips @media, so no adaptive CSS. Clipped
// to the iOS icon shape, transparent outside.
let markMarkup = mark.xmlString

/// The iOS icon outline on the 40-unit canvas: a superellipse |x|^5 + |y|^5 = 1, close to
/// Apple's continuous corners; the web gets the shape the system gives the app icon.
func iconShape(size: Double = 40, steps: Int = 192) -> String {
    let r = size / 2
    func axis(_ v: Double) -> Double { (v < 0 ? -1 : 1) * pow(abs(v), 2.0 / 5) }
    let points = (0..<steps).map { i -> String in
        let t = 2 * Double.pi * Double(i) / Double(steps)
        return String(format: "%.3f %.3f", r + r * axis(cos(t)), r + r * axis(sin(t)))
    }
    return "M" + points.joined(separator: "L") + "Z"
}
let canvas = ["viewBox", "width", "height"].compactMap { name in
    attr(root, name).map { "\(name)=\"\($0)\"" }
}
do {
    try fm.createDirectory(at: webDir, withIntermediateDirectories: true)
    for (name, background, ink) in [("light", css(paperHex), inkOnLight), ("dark", css(nightHex), inkOnDark)] {
        let page = """
            <svg xmlns="http://www.w3.org/2000/svg" \(canvas.joined(separator: " "))>
            <defs><clipPath id="icon-shape"><path d="\(iconShape())"/></clipPath></defs>
            <g clip-path="url(#icon-shape)">
            <rect width="40" height="40" fill="\(background)"/>
            \(inked(markMarkup, ink))
            </g>
            </svg>

            """
        try page.write(to: webDir.appending(path: "AppIcon-\(name).svg"), atomically: true, encoding: .utf8)
    }
} catch {
    fail("cannot write \(webDir.path): \(error)")
}
written.append(webDir.path)
// >>> shell:swift_ui,kotlin

// MARK: - The splash (launch screens)

// assets/icon/splash.svg is the source: its first <rect> the background, its transformed
// <g> the mark, its <text>s – if any – the tagline (outlined here: a launch screen cannot
// read the app's texts). Written, all generated:
// - iOS, the app's asset catalog: the colour LaunchBackground and the image set LaunchMark
//   (mark and tagline on the splash's canvas, transparent, 1x / 2x / 3x PNGs), which
//   Info.plist's UILaunchScreen names;
// - Android, the app's res/: values/splash_colors.xml (splash_background),
//   drawable/splash_mark.xml (the mark as a vector, centred in the splash icon's 288 dp
//   with all of it inside the 192 dp circle the system keeps) and, with a tagline,
//   drawable/splash_tagline.xml (the branding image's 200 × 80 dp, Android 12 and later).

let splashSource = repoRoot.appending(path: "assets/icon/splash.svg")

let splash: XMLDocument
do {
    splash = try XMLDocument(contentsOf: splashSource, options: [.nodePreserveAll])
} catch {
    fail("cannot read \(splashSource.path): \(error)")
}
guard let splashRoot = splash.rootElement() else {
    fail("no root in \(splashSource.lastPathComponent)")
}
let splashElements = (splashRoot.children ?? []).compactMap { $0 as? XMLElement }
let splashSize = CGSize(width: number(splashRoot, "width"), height: number(splashRoot, "height"))

/// `#RRGGBB` as its value.
func hexValue(_ colour: String) -> UInt32 {
    guard colour.hasPrefix("#"), colour.count == 7, let value = UInt32(colour.dropFirst(), radix: 16)
    else { fail("colour \(colour): #RRGGBB only") }
    return value
}

guard let backgroundRect = splashElements.first(where: { $0.name == "rect" }),
    let backgroundFill = attr(backgroundRect, "fill")
else { fail("no <rect fill=…> (the background) in \(splashSource.lastPathComponent)") }
let splashBackground = hexValue(backgroundFill)

/// An SVG `transform` list of `translate(x,y)` and `scale(s)`, applied right to left as SVG does.
func transform(_ list: String?) -> CGAffineTransform {
    (list ?? "").split(separator: ")").map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .reduce(CGAffineTransform.identity) { outer, item in
            let parts = item.split(separator: "(")
            let values =
                parts.count == 2
                ? parts[1].split(whereSeparator: { $0 == "," || $0 == " " }).compactMap { Double($0) }
                    .map { CGFloat($0) } : []
            let step: CGAffineTransform
            switch (parts.first.map(String.init), values.count) {
            case ("translate", 2): step = CGAffineTransform(translationX: values[0], y: values[1])
            case ("scale", 1): step = CGAffineTransform(scaleX: values[0], y: values[0])
            default: fail("transform \"\(item))\": translate(x,y) and scale(s) only")
            }
            return step.concatenating(outer)
        }
}

/// A filled area of the splash, in the splash's coordinates.
struct Ink {
    let path: CGPath
    let colour: UInt32
    let opacity: CGFloat
}

/// The shapes under `e` as inks, their transforms applied.
func inks(
    of e: XMLElement, transform outer: CGAffineTransform, inherited: [String: String], clips: [String: CGPath]
) -> [Ink] {
    switch e.name {
    case "defs":
        return []
    case "g":
        let inner = transform(attr(e, "transform")).concatenating(outer)
        return (e.children ?? []).compactMap { $0 as? XMLElement }.flatMap {
            inks(of: $0, transform: inner, inherited: styles(of: e, over: inherited), clips: clips)
        }
    default:
        let stroke = attr(e, "stroke") ?? inherited["stroke"]
        let stroked = stroke.map { $0 != "none" } ?? false
        guard let colour = stroked ? stroke : attr(e, "fill") ?? inherited["fill"] else {
            fail("<\(e.name ?? "?")> has neither stroke nor fill")
        }
        var placed = outer
        guard let path = outline(e, inherited: inherited, clips: clips).copy(using: &placed) else {
            fail("<\(e.name ?? "?")> cannot be placed")
        }
        return [Ink(path: path, colour: hexValue(colour), opacity: 1)]
    }
}

guard let splashMark = splashElements.first(where: { $0.name == "g" }) else {
    fail("no <g> (the mark) in \(splashSource.lastPathComponent)")
}
let markInks = inks(of: splashMark, transform: .identity, inherited: [:], clips: clipRects(in: splashMark))

/// A centred `<text>` in the system font, outlined.
func textInk(_ e: XMLElement) -> Ink {
    guard attr(e, "text-anchor") == "middle", attr(e, "font-family") == "system-ui" else {
        fail("<text>: text-anchor=\"middle\" and font-family=\"system-ui\" only")
    }
    let weights: [String: NSFont.Weight] = ["400": .regular, "500": .medium, "600": .semibold, "700": .bold]
    guard let weight = weights[attr(e, "font-weight") ?? "400"] else {
        fail("<text>: font-weight 400, 500, 600 or 700")
    }
    let font = NSFont.systemFont(ofSize: number(e, "font-size"), weight: weight)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: e.stringValue ?? "", attributes: [.font: font]))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    let origin = CGPoint(x: number(e, "x") - width / 2, y: number(e, "y"))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
        let attributes = CTRunGetAttributes(run) as NSDictionary
        guard let runFont = attributes[kCTFontAttributeName as String] else { continue }
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
        for (glyph, position) in zip(glyphs, positions) {
            // A space has no outline.
            guard let outline = CTFontCreatePathForGlyph(runFont as! CTFont, glyph, nil) else { continue }
            // Glyphs are drawn y up, the splash is y down.
            path.addPath(
                outline,
                transform: CGAffineTransform(
                    a: 1, b: 0, c: 0, d: -1, tx: origin.x + position.x, ty: origin.y - position.y))
        }
    }
    return Ink(path: path, colour: hexValue(attr(e, "fill") ?? "#000000"), opacity: number(e, "fill-opacity", default: 1))
}

/// The tagline; none in the template's splash.
let taglineInks = splashElements.filter { $0.name == "text" }.map(textInk)

/// Every point a path is drawn from (curves lie inside their control points).
func points(_ path: CGPath) -> [CGPoint] {
    var found: [CGPoint] = []
    path.applyWithBlock { element in
        let count: Int
        switch element.pointee.type {
        case .moveToPoint, .addLineToPoint: count = 1
        case .addQuadCurveToPoint: count = 2
        case .addCurveToPoint: count = 3
        default: count = 0
        }
        found += (0..<count).map { element.pointee.points[$0] }
    }
    return found
}

func bounds(_ inks: [Ink]) -> CGRect {
    inks.map { $0.path.boundingBoxOfPath }.reduce(CGRect.null) { $0.union($1) }
}

func moved(_ inks: [Ink], by t: CGAffineTransform) -> [Ink] {
    inks.map { ink in
        var t = t
        guard let path = ink.path.copy(using: &t) else { fail("cannot move a path") }
        return Ink(path: path, colour: ink.colour, opacity: ink.opacity)
    }
}

/// A generated file, its folder made.
func write(_ text: String, to url: URL) {
    do {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    } catch {
        fail("cannot write \(url.path): \(error)")
    }
}

let generatedNote =
    "Generated by `cargo xtask render-icon` (xtask/icon/make_icon.swift) from assets/icon/splash.svg – change the SVG, never this file."
// >>> shell:swift_ui

// iOS: the asset catalog.

let assetCatalog = repoRoot.appending(path: "shells/shell_swift_ui/MyApp/Assets.xcassets")

/// The inks drawn on a transparent canvas of `size` points at `scale`, as a PNG.
func writePNG(_ inks: [Ink], size: CGSize, scale: CGFloat, to url: URL) {
    let width = Int((size.width * scale).rounded())
    let height = Int((size.height * scale).rounded())
    guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fail("cannot draw \(url.lastPathComponent)") }
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: scale, y: -scale)
    for ink in inks {
        let c = ink.colour
        context.setFillColor(
            CGColor(
                srgbRed: CGFloat((c >> 16) & 0xFF) / 255, green: CGFloat((c >> 8) & 0xFF) / 255,
                blue: CGFloat(c & 0xFF) / 255, alpha: ink.opacity))
        context.addPath(ink.path)
        context.fillPath()
    }
    guard let image = context.makeImage(),
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fail("cannot write \(url.path)") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("cannot write \(url.path)") }
}

func json(_ object: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    else { fail("cannot write JSON") }
    return String(decoding: data, as: UTF8.self) + "\n"
}

let catalogInfo: [String: Any] = ["author": "xcode", "version": 1]
write(json(["info": catalogInfo]), to: assetCatalog.appending(path: "Contents.json"))
let backgroundSet = assetCatalog.appending(path: "LaunchBackground.colorset")
let markSet = assetCatalog.appending(path: "LaunchMark.imageset")
try? fm.removeItem(at: backgroundSet)
try? fm.removeItem(at: markSet)
write(
    json([
        "colors": [
            [
                "color": [
                    "color-space": "srgb",
                    "components": [
                        "alpha": "1.000",
                        "red": String(format: "0x%02X", (splashBackground >> 16) & 0xFF),
                        "green": String(format: "0x%02X", (splashBackground >> 8) & 0xFF),
                        "blue": String(format: "0x%02X", splashBackground & 0xFF),
                    ],
                ],
                "idiom": "universal",
            ]
        ],
        "info": catalogInfo,
    ]), to: backgroundSet.appending(path: "Contents.json"))
let scales: [(file: String, scale: CGFloat)] = [
    ("LaunchMark.png", 1), ("LaunchMark@2x.png", 2), ("LaunchMark@3x.png", 3),
]
write(
    json([
        "images": scales.map { ["filename": $0.file, "idiom": "universal", "scale": "\(Int($0.scale))x"] },
        "info": catalogInfo,
    ]), to: markSet.appending(path: "Contents.json"))
for (file, scale) in scales {
    writePNG(markInks + taglineInks, size: splashSize, scale: scale, to: markSet.appending(path: file))
}
written.append(assetCatalog.path)
// <<< shell:swift_ui
// >>> shell:kotlin

// Android: the resources.

let androidRes = repoRoot.appending(path: "shells/shell_kotlin/app/src/main/res")

func decimal(_ v: CGFloat) -> String {
    let text = String(format: "%.3f", v)
    return text.contains(".")
        ? String(text.reversed().drop(while: { $0 == "0" }).drop(while: { $0 == "." }).reversed())
        : text
}

/// A vector drawable of the inks on a viewport, shown at `dp`.
func vectorDrawable(_ inks: [Ink], viewport: CGSize, dp: CGSize) -> String {
    let paths = inks.map { ink in
        let alpha = ink.opacity < 1 ? " android:fillAlpha=\"\(decimal(ink.opacity))\"" : ""
        return "    <path android:fillColor=\"\(css(ink.colour))\"\(alpha)\n"
            + "        android:pathData=\"\(pathData(ink.path))\" />"
    }
    return """
        <?xml version="1.0" encoding="utf-8"?>
        <!-- \(generatedNote) -->
        <vector xmlns:android="http://schemas.android.com/apk/res/android"
            android:width="\(decimal(dp.width))dp"
            android:height="\(decimal(dp.height))dp"
            android:viewportWidth="\(decimal(viewport.width))"
            android:viewportHeight="\(decimal(viewport.height))">
        \(paths.joined(separator: "\n"))
        </vector>

        """
}

// The mark: the splash icon is 288 dp, of which the system keeps a circle of 192 dp – two
// thirds. The viewport is three times the mark's radius around its centre, so all of it
// lies in that circle.
let markBox = bounds(markInks)
let markCentre = CGPoint(x: markBox.midX, y: markBox.midY)
let markRadius = markInks.flatMap { points($0.path) }.map { hypot($0.x - markCentre.x, $0.y - markCentre.y) }.max() ?? 0
let markSide = 3 * markRadius
write(
    vectorDrawable(
        moved(markInks, by: CGAffineTransform(translationX: markSide / 2 - markCentre.x, y: markSide / 2 - markCentre.y)),
        viewport: CGSize(width: markSide, height: markSide), dp: CGSize(width: 288, height: 288)),
    to: androidRes.appending(path: "drawable/splash_mark.xml"))

// The tagline: the branding image is 200 × 80 dp; a splash unit is a dp (1x), scaled down
// only if the tagline does not fit. Without a tagline there is no branding image.
let taglineFile = androidRes.appending(path: "drawable/splash_tagline.xml")
if taglineInks.isEmpty {
    try? fm.removeItem(at: taglineFile)
} else {
    let brandingDp = CGSize(width: 200, height: 80)
    let taglineBox = bounds(taglineInks)
    let taglineFit = min(1, brandingDp.width / taglineBox.width, brandingDp.height / taglineBox.height)
    let taglineViewport = CGSize(width: brandingDp.width / taglineFit, height: brandingDp.height / taglineFit)
    write(
        vectorDrawable(
            moved(
                taglineInks,
                by: CGAffineTransform(
                    translationX: taglineViewport.width / 2 - taglineBox.midX,
                    y: taglineViewport.height / 2 - taglineBox.midY)),
            viewport: taglineViewport, dp: brandingDp),
        to: taglineFile)
}

write(
    """
    <?xml version="1.0" encoding="utf-8"?>
    <!-- \(generatedNote) -->
    <resources>
        <color name="splash_background">\(css(splashBackground))</color>
    </resources>

    """, to: androidRes.appending(path: "values/splash_colors.xml"))
written.append(androidRes.path)
// <<< shell:kotlin
// <<< shell:swift_ui,kotlin
// >>> shell:swift_ui

// MARK: - Previews via ictool

/// ictool ships inside Icon Composer, which ships inside the selected Xcode (26+).
func ictoolPath() -> String {
    let select = Process()
    let pipe = Pipe()
    select.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
    select.arguments = ["-p"]
    select.standardOutput = pipe
    try? select.run()
    select.waitUntilExit()
    let developer = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let candidates = [
        URL(fileURLWithPath: developer).deletingLastPathComponent()
            .appending(path: "Applications/Icon Composer.app/Contents/Executables/ictool").path,
        "/Applications/Icon Composer.app/Contents/Executables/ictool",
    ]
    guard let found = candidates.first(where: fm.isExecutableFile(atPath:)) else {
        fail("ictool not found; install Xcode 26+ or Icon Composer")
    }
    return found
}

/// The design generations this ictool can render: Xcode 27's knows 26 and 27; Xcode 26's
/// has no `--design-generation` and renders its own (nil).
func generations(_ ictool: String) -> [Int?] {
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: ictool)
    p.arguments = ["--help"]
    p.standardOutput = pipe
    p.standardError = pipe
    try? p.run()
    p.waitUntilExit()
    let help = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return help.contains("--design-generation") ? [26, 27] : [nil]
}

func render(_ ictool: String, _ rendition: String, px: Int, generation: Int?, to file: String) {
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: ictool)
    p.arguments =
        [
            iconDoc.path, "--export-image", "--output-file", file, "--platform", "iOS",
            "--rendition", rendition, "--width", "\(px)", "--height", "\(px)", "--scale", "1",
        ] + (generation.map { ["--design-generation", "\($0)"] } ?? [])
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { fail("cannot run ictool: \(error)") }
    p.waitUntilExit()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    // ictool reports document errors on stdout and still exits 0
    let report = output.filter { !$0.isWhitespace }
    guard p.terminationStatus == 0, fm.fileExists(atPath: file), report.isEmpty || report == "{}" else {
        fail("ictool \(rendition) gen \(generation.map(String.init) ?? "default"): \(output)")
    }
}

if let previewDir {
    let ictool = ictoolPath()
    do { try fm.createDirectory(atPath: previewDir, withIntermediateDirectories: true) } catch {
        fail("cannot create \(previewDir): \(error)")
    }
    for generation in generations(ictool) {
        let prefix = generation.map { "gen\($0)" } ?? "default"
        for rendition in ["Default", "Dark", "TintedLight", "TintedDark", "ClearLight", "ClearDark"] {
            render(ictool, rendition, px: 512, generation: generation, to: "\(previewDir)/\(prefix)-\(rendition).png")
        }
        render(ictool, "Default", px: 60, generation: generation, to: "\(previewDir)/\(prefix)-Default-60.png")
    }
    written.append(previewDir)
}
// <<< shell:swift_ui
print("ok: \(written.joined(separator: ", "))")
