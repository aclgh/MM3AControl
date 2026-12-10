import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icons.swift <resources-dir>\n", stderr)
    exit(1)
}

let resourcesDir = CommandLine.arguments.last!
let fileManager = FileManager.default
let iconBundleDir = "\(resourcesDir)/AppIcon.icon"
let iconAssetsDir = "\(iconBundleDir)/Assets"
try fileManager.createDirectory(atPath: iconAssetsDir, withIntermediateDirectories: true)

// Remove stale PNG icon layers if present from earlier builds
for stale in [
    "\(iconAssetsDir)/mm3a-black.png",
    "\(iconAssetsDir)/mm3a-white.png",
    "\(resourcesDir)/MenuBarMM3A.png"
] {
    if fileManager.fileExists(atPath: stale) {
        try? fileManager.removeItem(atPath: stale)
    }
}

struct Point {
    var x: Double
    var y: Double
}

struct SpeakerSpec {
    // Reference coordinates in 2048x2048 space matching AppIconSource.tiff
    let height: Double = 1102.0
    let wTopHalf: Double = 306.0
    let wBotHalf: Double = 428.0
    let radius: Double = 92.0

    let cx1: Double = 746.0
    let yTop1: Double = 357.0
    let cx2: Double = 1302.0
    let yTop2: Double = 589.0

    let tweeterOffsetY: Double = 247.0
    let tweeterRadius: Double = 95.5
    let wooferOffsetY: Double = 738.0
    let wooferOuterRadius: Double = 247.0
    let wooferInnerRadius: Double = 73.5

    var slope: Double { (wBotHalf - wTopHalf) / height }
    var theta: Double { atan(slope) }
    var dTop: Double { radius / tan((.pi / 2.0 + theta) / 2.0) }
    var dBot: Double { radius / tan((.pi / 2.0 - theta) / 2.0) }
}

func makeMM3ASVG(
    canvasSize: Double,
    targetSpan: Double,
    strokeHex: String,
    refStrokeWidth: Double,
    refGap: Double
) -> String {
    let spec = SpeakerSpec()
    let s = spec.slope
    let th = spec.theta
    let R = spec.radius
    let dTop = spec.dTop
    let dBot = spec.dBot

    let yBot1 = spec.yTop1 + spec.height
    let yBot2 = spec.yTop2 + spec.height

    // Outer bounds in reference space (including stroke half-width)
    let halfSW = refStrokeWidth / 2.0
    let minX = (spec.cx1 - spec.wBotHalf) - halfSW
    let maxX = (spec.cx2 + spec.wBotHalf) + halfSW
    let minY = spec.yTop1 - halfSW
    let maxY = yBot2 + halfSW
    let refW = maxX - minX
    let refH = maxY - minY
    let scale = targetSpan / max(refW, refH)

    let refCenterX = (minX + maxX) / 2.0
    let refCenterY = (minY + maxY) / 2.0
    let outCenter = canvasSize / 2.0

    func tx(_ x: Double) -> Double { (x - refCenterX) * scale + outCenter }
    func ty(_ y: Double) -> Double { (y - refCenterY) * scale + outCenter }
    func ts(_ v: Double) -> Double { v * scale }
    func f(_ v: Double) -> String { String(format: "%.2f", v) }
    func pt(_ x: Double, _ y: Double) -> String { "\(f(tx(x))) \(f(ty(y)))" }

    let clear = halfSW + refGap
    let rOut = f(ts(R))
    let swOut = f(ts(refStrokeWidth))

    // 1. Back speaker open cabinet path (counter-clockwise from right-side cutoff to bottom-edge cutoff)
    let yStart = spec.yTop2 - clear
    let xStart = spec.cx1 + spec.wTopHalf + (yStart - spec.yTop1) * s

    let trRight = Point(x: spec.cx1 + spec.wTopHalf + dTop * sin(th), y: spec.yTop1 + dTop * cos(th))
    let trTop = Point(x: spec.cx1 + spec.wTopHalf - dTop, y: spec.yTop1)
    let tlTop = Point(x: spec.cx1 - spec.wTopHalf + dTop, y: spec.yTop1)
    let tlLeft = Point(x: spec.cx1 - spec.wTopHalf - dTop * sin(th), y: spec.yTop1 + dTop * cos(th))
    let blLeft = Point(x: spec.cx1 - spec.wBotHalf + dBot * sin(th), y: yBot1 - dBot * cos(th))
    let blBot = Point(x: spec.cx1 - spec.wBotHalf + dBot, y: yBot1)

    let frontLeftAtYBot1 = (spec.cx2 - spec.wTopHalf) - (yBot1 - spec.yTop2) * s
    let xEnd = frontLeftAtYBot1 - clear / cos(th)

    let backCabinetD = [
        "M \(pt(xStart, yStart))",
        "L \(pt(trRight.x, trRight.y))",
        "A \(rOut) \(rOut) 0 0 0 \(pt(trTop.x, trTop.y))",
        "L \(pt(tlTop.x, tlTop.y))",
        "A \(rOut) \(rOut) 0 0 0 \(pt(tlLeft.x, tlLeft.y))",
        "L \(pt(blLeft.x, blLeft.y))",
        "A \(rOut) \(rOut) 0 0 0 \(pt(blBot.x, blBot.y))",
        "L \(pt(xEnd, yBot1))"
    ].joined(separator: " ")

    // 2. Back woofer outer ring clipped by front speaker left cutoff line: x(y) = x0 - s * y
    let cy1 = spec.yTop1 + spec.wooferOffsetY
    let rw = spec.wooferOuterRadius
    let x0 = (spec.cx2 - spec.wTopHalf) + spec.yTop2 * s - clear / cos(th)
    let a = x0 - spec.cx1
    let quadA = 1.0 + s * s
    let quadB = -2.0 * (a * s + cy1)
    let quadC = a * a + cy1 * cy1 - rw * rw
    let disc = max(0.0, quadB * quadB - 4.0 * quadA * quadC)
    let wy1 = (-quadB - sqrt(disc)) / (2.0 * quadA)
    let wy2 = (-quadB + sqrt(disc)) / (2.0 * quadA)
    let wx1 = x0 - s * wy1
    let wx2 = x0 - s * wy2
    let rwOut = f(ts(rw))
    let backWooferD = "M \(pt(wx1, wy1)) A \(rwOut) \(rwOut) 0 1 0 \(pt(wx2, wy2))"

    // 3. Front speaker closed cabinet path (clockwise)
    let fTLTop = Point(x: spec.cx2 - spec.wTopHalf + dTop, y: spec.yTop2)
    let fTRTop = Point(x: spec.cx2 + spec.wTopHalf - dTop, y: spec.yTop2)
    let fTRRight = Point(x: spec.cx2 + spec.wTopHalf + dTop * sin(th), y: spec.yTop2 + dTop * cos(th))
    let fBRRight = Point(x: spec.cx2 + spec.wBotHalf - dBot * sin(th), y: yBot2 - dBot * cos(th))
    let fBRBot = Point(x: spec.cx2 + spec.wBotHalf - dBot, y: yBot2)
    let fBLBot = Point(x: spec.cx2 - spec.wBotHalf + dBot, y: yBot2)
    let fBLLeft = Point(x: spec.cx2 - spec.wBotHalf + dBot * sin(th), y: yBot2 - dBot * cos(th))
    let fTLLeft = Point(x: spec.cx2 - spec.wTopHalf - dTop * sin(th), y: spec.yTop2 + dTop * cos(th))

    let frontCabinetD = [
        "M \(pt(fTLTop.x, fTLTop.y))",
        "L \(pt(fTRTop.x, fTRTop.y))",
        "A \(rOut) \(rOut) 0 0 1 \(pt(fTRRight.x, fTRRight.y))",
        "L \(pt(fBRRight.x, fBRRight.y))",
        "A \(rOut) \(rOut) 0 0 1 \(pt(fBRBot.x, fBRBot.y))",
        "L \(pt(fBLBot.x, fBLBot.y))",
        "A \(rOut) \(rOut) 0 0 1 \(pt(fBLLeft.x, fBLLeft.y))",
        "L \(pt(fTLLeft.x, fTLLeft.y))",
        "A \(rOut) \(rOut) 0 0 1 \(pt(fTLTop.x, fTLTop.y))",
        "Z"
    ].joined(separator: " ")

    let rTweeter = f(ts(spec.tweeterRadius))
    let rWooferOuter = f(ts(spec.wooferOuterRadius))
    let rWooferInner = f(ts(spec.wooferInnerRadius))

    let sizeInt = Int(canvasSize.rounded())
    return """
    <svg xmlns="http://www.w3.org/2000/svg" width="\(sizeInt)" height="\(sizeInt)" viewBox="0 0 \(sizeInt) \(sizeInt)">
      <g fill="none" stroke="\(strokeHex)" stroke-width="\(swOut)" stroke-linecap="butt" stroke-linejoin="round">
        <path d="\(backCabinetD)"/>
        <circle cx="\(f(tx(spec.cx1)))" cy="\(f(ty(spec.yTop1 + spec.tweeterOffsetY)))" r="\(rTweeter)"/>
        <path d="\(backWooferD)"/>
        <circle cx="\(f(tx(spec.cx1)))" cy="\(f(ty(cy1)))" r="\(rWooferInner)"/>
        <path d="\(frontCabinetD)"/>
        <circle cx="\(f(tx(spec.cx2)))" cy="\(f(ty(spec.yTop2 + spec.tweeterOffsetY)))" r="\(rTweeter)"/>
        <circle cx="\(f(tx(spec.cx2)))" cy="\(f(ty(spec.yTop2 + spec.wooferOffsetY)))" r="\(rWooferOuter)"/>
        <circle cx="\(f(tx(spec.cx2)))" cy="\(f(ty(spec.yTop2 + spec.wooferOffsetY)))" r="\(rWooferInner)"/>
      </g>
    </svg>
    """
}

// 1. App Icon SVG layers (1024x1024 viewBox, artwork span 680px)
let blackSVG = makeMM3ASVG(
    canvasSize: 1024,
    targetSpan: 680,
    strokeHex: "#14171C",
    refStrokeWidth: 46,
    refGap: 46
)
let whiteSVG = makeMM3ASVG(
    canvasSize: 1024,
    targetSpan: 680,
    strokeHex: "#F5F7FC",
    refStrokeWidth: 46,
    refGap: 46
)

try blackSVG.write(toFile: "\(iconAssetsDir)/mm3a-black.svg", atomically: true, encoding: .utf8)
try whiteSVG.write(toFile: "\(iconAssetsDir)/mm3a-white.svg", atomically: true, encoding: .utf8)

// 2. Menu Bar SVG (100x100 viewBox, optical thicker stroke for crisp 16-18pt rendering)
let menuBarSVG = makeMM3ASVG(
    canvasSize: 100,
    targetSpan: 90,
    strokeHex: "#000000",
    refStrokeWidth: 72,
    refGap: 58
)
try menuBarSVG.write(toFile: "\(resourcesDir)/MenuBarMM3A.svg", atomically: true, encoding: .utf8)

// 3. Icon Composer icon.json referencing SVG layers
let iconJSON = """
{
  "fill-specializations" : [
    {
      "value" : {
        "linear-gradient" : [
          "extended-srgb:1.00000,1.00000,1.00000,1.00000",
          "extended-srgb:0.93500,0.94500,0.96000,1.00000"
        ]
      }
    },
    {
      "appearance" : "dark",
      "value" : {
        "linear-gradient" : [
          "extended-srgb:0.16000,0.18000,0.22000,1.00000",
          "extended-srgb:0.08500,0.09500,0.12500,1.00000"
        ]
      }
    },
    {
      "appearance" : "tinted",
      "value" : {
        "solid" : "extended-srgb:0.12000,0.13000,0.16000,1.00000"
      }
    }
  ],
  "groups" : [
    {
      "hidden-specializations" : [
        {
          "value" : false
        },
        {
          "appearance" : "dark",
          "value" : true
        },
        {
          "appearance" : "tinted",
          "value" : true
        }
      ],
      "layers" : [
        {
          "glass" : false,
          "image-name" : "mm3a-black.svg",
          "name" : "MM3A-Light"
        }
      ],
      "name" : "LightGroup"
    },
    {
      "hidden-specializations" : [
        {
          "value" : true
        },
        {
          "appearance" : "dark",
          "value" : false
        },
        {
          "appearance" : "tinted",
          "value" : false
        }
      ],
      "layers" : [
        {
          "glass" : false,
          "image-name" : "mm3a-white.svg",
          "name" : "MM3A-Dark"
        }
      ],
      "name" : "DarkGroup"
    }
  ],
  "supported-platforms" : {
    "squares" : [
      "macOS"
    ]
  }
}
"""
try iconJSON.write(toFile: "\(iconBundleDir)/icon.json", atomically: true, encoding: .utf8)

print("Generated vector SVG icon assets in \(resourcesDir)")
