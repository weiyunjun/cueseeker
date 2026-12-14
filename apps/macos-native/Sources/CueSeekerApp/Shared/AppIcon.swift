import AppKit
import SwiftUI

/// Every icon the interface can draw.
///
/// Views name a case here rather than a graphic, so the drawing can change
/// without touching the interface. Each raw value is the asset that backs the
/// case — Phosphor's, or one drawn to the same spec; the assets live under
/// `Resources/Icons`.
enum AppIcon: String, CaseIterable, Sendable {
    case caretLeft = "caret-left"
    case caretRight = "caret-right"
    case caretDown = "caret-down"
    case sidebarSimple = "sidebar-simple"
    case arrowLeft = "arrow-left"
    case arrowRight = "arrow-right"
    case arrowUUpLeft = "arrow-u-up-left"
    case x = "x"
    case check = "check"
    case magnifyingGlass = "magnifying-glass"
    case funnel = "funnel"
    case arrowsDownUp = "arrows-down-up"
    case arrowElbowDownLeft = "arrow-elbow-down-left"
    case squaresFour = "squares-four"
    case folder = "folder"
    case folderOpen = "folder-open"
    case finder = "finder"
    case folderWebdav = "folder-webdav"
    case folderSmb = "folder-smb"
    case folderFtp = "folder-ftp"
    case folderNfs = "folder-nfs"
    case cloud = "cloud"
    case bookmarkSimple = "bookmark-simple"
    case bookmarkSimpleSlash = "bookmark-simple-slash"
    case clock = "clock"
    case gear = "gear"
    case gearFine = "gear-fine"
    case taskList = "task-list"
    case list = "list"
    case listChecks = "list-checks"
    case folderPlus = "folder-plus"
    case folderMinus = "folder-minus"
    case plus = "plus"
    case minus = "minus"
    case arrowClockwise = "arrow-clockwise"
    case arrowCounterClockwise = "arrow-counter-clockwise"
    case minusCircle = "minus-circle"
    case stack = "stack"
    case video = "video"
    case subtitles = "subtitles"
    case subtitlesSlash = "subtitles-slash"
    case warning = "warning"
    case warningCircle = "warning-circle"
    case checkCircle = "check-circle"
    case circle = "circle"
    case playCircle = "play-circle"
    case clockCounterClockwise = "clock-counter-clockwise"
    case question = "question"
    case info = "info"
    case pencilSimple = "pencil-simple"
    case trash = "trash"
    case copy = "copy"
    case clipboard = "clipboard"
    case export = "export"
    case linkSimple = "link-simple"
    case arrowSquareOut = "arrow-square-out"
    case envelopeSimple = "envelope-simple"
    case githubLogo = "github-logo"
    case bilibiliLogo = "bilibili-logo"
    case xLogo = "x-logo"
    case play = "play"
    case pause = "pause"
    case skipBack = "skip-back"
    case skipForward = "skip-forward"
    case repeatIcon = "repeat"
    case camera = "camera"
    case imagesSquare = "images-square"
    case speedometer = "speedometer"
    case cornersOut = "corners-out"
    case cornersIn = "corners-in"
    case dotsThreeVertical = "dots-three-vertical"
    case dotsThree = "dots-three"
    case dotsSixVertical = "dots-six-vertical"
    case speakerX = "speaker-x"
    case speakerLow = "speaker-low"
    case speakerHigh = "speaker-high"
    case textAa = "text-aa"
    case globe = "globe"
    case eye = "eye"
    case hardDrives = "hard-drives"
    case hammer = "hammer"
    case keyboard = "keyboard"
    case fileArrowDown = "file-arrow-down"
    case signOut = "sign-out"
    case power = "power"
    case ankiStar = "anki-star"

    var folderProtocolBadge: String? {
        switch self {
        case .folderWebdav:
            return "DAV"
        case .folderSmb:
            return "SMB"
        case .folderFtp:
            return "FTP"
        case .folderNfs:
            return "NFS"
        default:
            return nil
        }
    }
}

/// Which cut of an icon to draw.
///
/// `regular` is the stroke master, whose line width follows the size the call
/// site asks for. `fill` is the solid state variant; it has no line to adjust,
/// so the call site asks for it directly.
enum AppIconWeight: String, Sendable {
    case regular
    case fill
}

/// The line width drawn at each display size, in points.
///
/// Mirrors the line width table in `docs/human/design/Icon Registry.md`. A
/// size missing here has no documented width and has to be added there before
/// an icon is drawn at it.
enum AppIconLineWidth {
    static let bySize: [CGFloat: CGFloat] = [
        12: 1.15,
        14: 1.15,
        16: 1.20,
        18: 1.30,
        20: 1.30,
        21: 1.35,
        23: 1.40,
        24: 1.40,
        31: 1.50,
        42: 1.90,
        47: 2.10,
    ]

    /// Every stroke master draws its lines 16 units wide on a 256-unit grid.
    static let master: CGFloat = 16

    /// The master width that shows `bySize[size]` points of line once the
    /// 256-unit grid is drawn `size` points wide.
    static func units(forSize size: CGFloat) -> CGFloat {
        guard let points = bySize[size] else {
            assertionFailure("No documented line width for a \(size)pt icon")
            return master
        }
        return points * 256 / size
    }
}

@MainActor
enum AppIconStore {
    private static var cache: [String: NSImage] = [:]

    static func image(
        _ icon: AppIcon,
        size: CGFloat,
        weight: AppIconWeight = .regular
    ) -> NSImage? {
        if icon == .finder {
            if let cached = cache[icon.rawValue] {
                return cached
            }
            let image = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
            image.isTemplate = false
            cache[icon.rawValue] = image
            return image
        }

        let name = assetName(icon, weight: weight)
        let key = "\(name)-\(size)"

        if let cached = cache[key] {
            return cached
        }

        guard let url = Bundle.appResources.url(forResource: name, withExtension: "svg"),
              let master = try? String(contentsOf: url, encoding: .utf8),
              let image = NSImage(data: Data(settingLineWidth(of: master, forSize: size).utf8))
        else {
            return nil
        }

        // The assets carry no colour of their own; the interface tints them
        // through the same foreground styles the symbols used.
        image.isTemplate = true
        cache[key] = image
        return image
    }

    /// The master with its line width replaced by the one documented for
    /// `size`. The fill cut draws no lines and passes through unchanged.
    private static func settingLineWidth(of master: String, forSize size: CGFloat) -> String {
        master.replacingOccurrences(
            of: "stroke-width=\"\(Int(AppIconLineWidth.master))\"",
            with: "stroke-width=\"\(AppIconLineWidth.units(forSize: size))\""
        )
    }

    /// The same glyph already filled with one colour, for the places that
    /// draw through AppKit instead of SwiftUI. Table rows redraw these while
    /// scrolling, so each icon/size/colour combination is rasterised once.
    static func tintedImage(
        _ icon: AppIcon,
        size: CGFloat,
        color: NSColor,
        weight: AppIconWeight = .regular
    ) -> NSImage? {
        ensureSystemColorObserver()
        let key = "\(assetName(icon, weight: weight))-\(size)-\(color.hashValue)"

        if let cached = tintedCache[key] {
            return cached
        }

        guard let base = image(icon, size: size, weight: weight) else {
            return nil
        }

        let bounds = NSRect(x: 0, y: 0, width: size, height: size)
        let tinted = NSImage(size: bounds.size)
        tinted.lockFocus()
        base.draw(in: bounds)
        color.set()
        bounds.fill(using: .sourceAtop)
        tinted.unlockFocus()

        tintedCache[key] = tinted
        return tinted
    }

    private struct TintedCGImageKey: Hashable { let icon: AppIcon; let weight: AppIconWeight; let sizeTenths, scale: Int; let rgba: UInt32 }

    static func tintedCGImage(
        _ icon: AppIcon, size: CGFloat, color: NSColor, weight: AppIconWeight = .regular, appearance: NSAppearance, scale: CGFloat
    ) -> CGImage? {
        ensureSystemColorObserver()
        let s = max(1, scale.rounded())
        var c = color
        appearance.performAsCurrentDrawingAppearance { c = color.usingColorSpace(.sRGB) ?? color }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        let rgba = (UInt32(min(255, max(0, (r * 255).rounded()))) << 24) | (UInt32(min(255, max(0, (g * 255).rounded()))) << 16)
            | (UInt32(min(255, max(0, (b * 255).rounded()))) << 8) | UInt32(min(255, max(0, (a * 255).rounded())))
        let key = TintedCGImageKey(icon: icon, weight: weight, sizeTenths: Int((size * 10).rounded()), scale: Int(s), rgba: rgba)
        if let cached = tintedCGImageCache[key] { return cached }
        guard let base = image(icon, size: size, weight: weight) else { return nil }
        let px = max(1, Int((size * s).rounded()))
        guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.scaleBy(x: s, y: s)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let bounds = NSRect(x: 0, y: 0, width: size, height: size)
        base.draw(in: bounds); c.setFill(); bounds.fill(using: .sourceAtop)
        NSGraphicsContext.restoreGraphicsState()
        guard let cgImage = ctx.makeImage() else { return nil }
        tintedCGImageCache[key] = cgImage
        return cgImage
    }

    private static var tintedCache: [String: NSImage] = [:]
    private static var tintedCGImageCache: [TintedCGImageKey: CGImage] = [:]
    private static var isObservingSystemColors = false

    private static func ensureSystemColorObserver() {
        guard !isObservingSystemColors else { return }
        isObservingSystemColors = true
        NotificationCenter.default.addObserver(
            forName: NSColor.systemColorsDidChangeNotification,
            object: nil,
            queue: nil
        ) { _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    tintedCache.removeAll()
                    tintedCGImageCache.removeAll()
                }
            } else {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        tintedCache.removeAll()
                        tintedCGImageCache.removeAll()
                    }
                }
            }
        }
    }

    private static func assetName(_ icon: AppIcon, weight: AppIconWeight) -> String {
        switch weight {
        case .regular:
            icon.rawValue
        case .fill:
            "\(icon.rawValue)-fill"
        }
    }
}

/// One icon drawn at a fixed size, tinted by the surrounding foreground style.
struct AppIconImage: View {
    let icon: AppIcon
    let size: CGFloat
    var weight: AppIconWeight?

    init(_ icon: AppIcon, size: CGFloat, weight: AppIconWeight? = nil) {
        self.icon = icon
        self.size = size
        self.weight = weight
    }

    var body: some View {
        if let badge = icon.folderProtocolBadge, (weight ?? .regular) == .regular {
            ProtocolFolderIconView(badge: badge, size: size)
                .frame(width: size, height: size)
        } else if let image = AppIconStore.image(icon, size: size, weight: weight ?? .regular) {
            Image(nsImage: image)
                .resizable()
                .renderingMode(image.isTemplate ? .template : .original)
                .interpolation(.high)
                .frame(width: size, height: size)
        }
    }
}

private struct ProtocolFolderIconView: View {
    let badge: String
    let size: CGFloat

    var body: some View {
        let scale = size / 20.0
        let folderWidth = 17.0 * scale
        let folderHeight = folderWidth * 0.78
        let strokeWidth = AppIconLineWidth.bySize[size] ?? (1.30 * scale)
        let labelFontSize: CGFloat = {
            if badge.count > 4 {
                return size >= 20 ? (7.5 * scale) : (5.4 * (size / 18.0))
            }
            return 8.5 * scale
        }()

        VStack(spacing: 1.0 * scale) {
            ProtocolFolderOutlineShape()
                .stroke(
                    style: StrokeStyle(
                        lineWidth: strokeWidth,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                .frame(width: folderWidth, height: folderHeight)

            Text(badge)
                .font(.system(size: labelFontSize, weight: .bold))
                .kerning(-0.2 * scale)
                .lineLimit(1)
                .fixedSize()
        }
        .fixedSize()
    }
}

private struct ProtocolFolderOutlineShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 256.0
        let sy = rect.height / 200.0
        let rScale = min(sx, sy)

        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        var path = Path()

        // Folder body (y: 64..184 on 256x200 grid)
        path.move(to: pt(32, 64))
        path.addArc(tangent1End: pt(224, 64), tangent2End: pt(224, 184), radius: 8 * rScale)
        path.addArc(tangent1End: pt(224, 184), tangent2End: pt(32, 184), radius: 7.11 * rScale)
        path.addArc(tangent1End: pt(32, 184), tangent2End: pt(32, 64), radius: 7.4 * rScale)
        path.addLine(to: pt(32, 64))
        path.closeSubpath()

        // Folder tab (y: 32..64 on 256x200 grid)
        path.move(to: pt(32, 64))
        path.addArc(tangent1End: pt(32, 32), tangent2End: pt(96, 32), radius: 8 * rScale)
        path.addArc(tangent1End: pt(96, 32), tangent2End: pt(128, 64), radius: 8 * rScale)
        path.addLine(to: pt(128, 64))

        return path
    }
}

enum AppAccentDuotoneIconMetrics {
    static let baseOpacity = WorkbenchControlMetrics.redesignCardIconAccentBaseOpacity
    static let folderTabOpacity = WorkbenchControlMetrics.redesignCardIconAccentFolderTabOpacity
    static let ankiLinesOpacity = WorkbenchControlMetrics.redesignCardIconAccentAnkiLineOpacity
    static let foregroundOpacity = WorkbenchControlMetrics.redesignCardIconAccentForegroundOpacity

    static let supportedIcons: Set<AppIcon> = [
        .folder,
        .folderWebdav,
        .folderSmb,
        .folderFtp,
        .folderNfs,
        .folderPlus,
        .folderMinus,
        .video,
        .subtitles,
        .ankiStar,
        .arrowClockwise,
        .pencilSimple,
    ]
}

/// Borderless monochrome-duotone large icon rendered with the system accent
/// color tokens (`cardIconAccentBase` / `cardIconAccentFolderTab` /
/// `cardIconAccentAnkiLine` / `cardIconAccentForeground`).
struct AppAccentDuotoneIconView: View {
    let icon: AppIcon
    let size: CGFloat

    private var s: CGFloat {
        size / 256.0
    }

    var body: some View {
        Group {
            switch icon {
            case .folder:
                folderIconView(symbol: .none)
            case .folderWebdav:
                folderIconView(symbol: .text("DAV"))
            case .folderSmb:
                folderIconView(symbol: .text("SMB"))
            case .folderFtp:
                folderIconView(symbol: .text("FTP"))
            case .folderNfs:
                folderIconView(symbol: .text("NFS"))
            case .folderPlus:
                folderIconView(symbol: .plus)
            case .folderMinus:
                folderIconView(symbol: .minus)
            case .video:
                videoIconView
            case .subtitles:
                subtitlesIconView
            case .ankiStar:
                ankiIconView
            case .arrowClockwise:
                indexIconView
            case .pencilSimple:
                renameIconView
            default:
                AppIconImage(icon, size: size)
                    .foregroundStyle(WorkbenchRedesignColors.cardIconAccentForeground)
            }
        }
        .frame(width: size, height: size)
    }

    private enum FolderCenterSymbol {
        case none
        case plus
        case minus
        case text(String)
    }

    private func folderIconView(symbol: FolderCenterSymbol) -> some View {
        ZStack {
            AccentDuotoneFolderTabShape()
                .fill(WorkbenchRedesignColors.cardIconAccentFolderTab)

            AccentDuotoneFolderBodyShape()
                .fill(WorkbenchRedesignColors.cardIconAccentBase)

            switch symbol {
            case .none:
                EmptyView()
            case .plus:
                AccentDuotoneFolderPlusSymbolShape()
                    .stroke(
                        WorkbenchRedesignColors.cardIconAccentForeground,
                        style: StrokeStyle(lineWidth: 15 * s, lineCap: .round)
                    )
            case .minus:
                AccentDuotoneFolderMinusSymbolShape()
                    .stroke(
                        WorkbenchRedesignColors.cardIconAccentForeground,
                        style: StrokeStyle(lineWidth: 15 * s, lineCap: .round)
                    )
            case .text(let badge):
                Text(badge)
                    .font(.system(size: 62 * s, weight: .heavy, design: .rounded))
                    .kerning(1.0 * s)
                    .foregroundStyle(WorkbenchRedesignColors.cardIconAccentForeground)
                    .lineLimit(1)
                    .fixedSize()
                    .position(x: 128 * s, y: 142 * s)
            }
        }
    }

    private var videoIconView: some View {
        ZStack {
            AccentDuotoneMediaRectShape()
                .fill(WorkbenchRedesignColors.cardIconAccentBase)

            AccentDuotonePlayTriangleShape()
                .fill(WorkbenchRedesignColors.cardIconAccentForeground)
        }
    }

    private var subtitlesIconView: some View {
        ZStack {
            AccentDuotoneMediaRectShape()
                .fill(WorkbenchRedesignColors.cardIconAccentBase)

            AccentDuotoneSubtitleBarsShape()
                .stroke(
                    WorkbenchRedesignColors.cardIconAccentForeground,
                    style: StrokeStyle(lineWidth: 20 * s, lineCap: .round)
                )
        }
    }

    private var ankiIconView: some View {
        ZStack {
            AccentDuotoneAnkiCardShape()
                .fill(WorkbenchRedesignColors.cardIconAccentBase)

            AccentDuotoneAnkiLinesShape()
                .stroke(
                    WorkbenchRedesignColors.cardIconAccentAnkiLine,
                    style: StrokeStyle(lineWidth: 15 * s, lineCap: .round)
                )

            AccentDuotoneAnkiStarShape()
                .fill(Color.black)
                .overlay(
                    AccentDuotoneAnkiStarShape()
                        .stroke(
                            Color.black,
                            style: StrokeStyle(
                                lineWidth: 38 * 0.62 * s,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                )
                .blendMode(.destinationOut)

            AccentDuotoneAnkiStarShape()
                .fill(WorkbenchRedesignColors.cardIconAccentForeground)
                .overlay(
                    AccentDuotoneAnkiStarShape()
                        .stroke(
                            WorkbenchRedesignColors.cardIconAccentForeground,
                            style: StrokeStyle(
                                lineWidth: 14 * 0.62 * s,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                )
        }
        .compositingGroup()
    }

    private var indexIconView: some View {
        ZStack {
            AccentDuotoneIndexCircleShape()
                .fill(WorkbenchRedesignColors.cardIconAccentBase)

            AccentDuotoneIndexArrowShape()
                .stroke(
                    WorkbenchRedesignColors.cardIconAccentForeground,
                    style: StrokeStyle(
                        lineWidth: 12.5 * s,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
        }
    }

    private var renameIconView: some View {
        AccentDuotoneRenamePencilShape()
            .fill(WorkbenchRedesignColors.cardIconAccentAnkiLine)
    }
}

private struct AccentDuotoneFolderTabShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(20, 90))
        path.addLine(to: pt(20, 54))
        path.addArc(
            center: pt(38, 54),
            radius: 18 * s,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        path.addArc(
            tangent1End: pt(98, 36),
            tangent2End: pt(128, 68),
            radius: 16 * s
        )
        path.addLine(to: pt(128, 68))
        path.addLine(to: pt(42, 68))
        path.addArc(
            center: pt(42, 90),
            radius: 22 * s,
            startAngle: .degrees(270),
            endAngle: .degrees(180),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }
}

private struct AccentDuotoneFolderBodyShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(42, 68))
        path.addLine(to: pt(214, 68))
        path.addArc(
            center: pt(214, 90),
            radius: 22 * s,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )
        path.addLine(to: pt(236, 194))
        path.addArc(
            center: pt(214, 194),
            radius: 22 * s,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        path.addLine(to: pt(42, 216))
        path.addArc(
            center: pt(42, 194),
            radius: 22 * s,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        path.addLine(to: pt(20, 90))
        path.addArc(
            center: pt(42, 90),
            radius: 22 * s,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

private struct AccentDuotoneFolderPlusSymbolShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(128, 112))
        path.addLine(to: pt(128, 172))
        path.move(to: pt(98, 142))
        path.addLine(to: pt(158, 142))
        return path
    }
}

private struct AccentDuotoneFolderMinusSymbolShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(96, 142))
        path.addLine(to: pt(160, 142))
        return path
    }
}

private struct AccentDuotoneMediaRectShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let mediaRect = CGRect(
            x: rect.minX + 20 * s,
            y: rect.minY + 44 * s,
            width: 216 * s,
            height: 168 * s
        )
        return Path(roundedRect: mediaRect, cornerRadius: 26 * s, style: .circular)
    }
}

private struct AccentDuotonePlayTriangleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(106, 99))
        path.addCurve(to: pt(115, 94.2), control1: pt(106, 94.5), control2: pt(111, 91.8))
        path.addLine(to: pt(156, 120.2))
        path.addCurve(to: pt(156, 130.8), control1: pt(159.8, 122.6), control2: pt(159.8, 128.4))
        path.addLine(to: pt(115, 156.8))
        path.addCurve(to: pt(106, 152), control1: pt(111, 159.2), control2: pt(106, 156.5))
        path.closeSubpath()
        return path
    }
}

private struct AccentDuotoneSubtitleBarsShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(56, 132))
        path.addLine(to: pt(80, 132))
        path.move(to: pt(112, 132))
        path.addLine(to: pt(200, 132))
        path.move(to: pt(56, 168))
        path.addLine(to: pt(148, 168))
        path.move(to: pt(180, 168))
        path.addLine(to: pt(200, 168))
        return path
    }
}

private struct AccentDuotoneAnkiCardShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let cardRect = CGRect(
            x: rect.minX + 24 * s,
            y: rect.minY + 24 * s,
            width: 204 * s,
            height: 204 * s
        )
        return Path(roundedRect: cardRect, cornerRadius: 36 * s, style: .circular)
    }
}

private struct AccentDuotoneAnkiLinesShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(56, 70))
        path.addLine(to: pt(90, 70))
        path.move(to: pt(112, 70))
        path.addLine(to: pt(148, 70))
        path.move(to: pt(56, 104))
        path.addLine(to: pt(122, 104))
        path.move(to: pt(56, 142))
        path.addLine(to: pt(100, 142))
        path.move(to: pt(56, 176))
        path.addLine(to: pt(82, 176))
        return path
    }
}

private struct AccentDuotoneAnkiStarShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func starPt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(
                x: rect.minX + (74.0 + x * 0.62) * s,
                y: rect.minY + (72.0 + y * 0.62) * s
            )
        }

        let points: [(CGFloat, CGFloat)] = [
            (107.5, 32),
            (152, 83),
            (218, 68),
            (183, 128),
            (218, 188),
            (152, 173),
            (107.5, 224),
            (101, 156),
            (38, 128),
            (101, 100),
        ]

        var path = Path()
        if let first = points.first {
            path.move(to: starPt(first.0, first.1))
            for point in points.dropFirst() {
                path.addLine(to: starPt(point.0, point.1))
            }
            path.closeSubpath()
        }
        return path
    }
}

private struct AccentDuotoneIndexCircleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let circleRect = CGRect(
            x: rect.minX + 18 * s,
            y: rect.minY + 18 * s,
            width: 220 * s,
            height: 220 * s
        )
        return Path(ellipseIn: circleRect)
    }
}

private struct AccentDuotoneIndexArrowShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.addArc(
            center: pt(128, 128),
            radius: 48 * s,
            startAngle: .degrees(45),
            endAngle: .degrees(316.3),
            clockwise: false
        )
        path.addLine(to: pt(178, 109))

        path.move(to: pt(145, 109))
        path.addLine(to: pt(178, 109))
        path.addLine(to: pt(178, 76))
        return path
    }
}

private struct AccentDuotoneRenamePencilShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()

        // Bottom-left pencil shaft (with 6-unit diagonal gap from head)
        path.move(to: pt(36, 208))
        path.addLine(to: pt(36, 156.5))
        path.addArc(
            center: pt(48, 156.5),
            radius: 12 * s,
            startAngle: .degrees(180),
            endAngle: .degrees(225),
            clockwise: false
        )
        path.addLine(to: pt(132, 55.5))
        path.addLine(to: pt(200.5, 124))
        path.addLine(to: pt(108, 216.5))
        path.addArc(
            center: pt(99.5, 208),
            radius: 12 * s,
            startAngle: .degrees(45),
            endAngle: .degrees(90),
            clockwise: false
        )
        path.addLine(to: pt(48, 220))
        path.addArc(
            center: pt(48, 208),
            radius: 12 * s,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        path.closeSubpath()

        // Top-right pencil head (same 44% accent color, separated by diagonal gap)
        path.move(to: pt(144, 43.5))
        path.addLine(to: pt(164, 23.5))
        path.addArc(
            center: pt(175.3137, 34.8137),
            radius: 16 * s,
            startAngle: .degrees(225),
            endAngle: .degrees(315),
            clockwise: false
        )
        path.addLine(to: pt(232.5, 69.3726))
        path.addArc(
            center: pt(221.1863, 80.6863),
            radius: 16 * s,
            startAngle: .degrees(-45),
            endAngle: .degrees(45),
            clockwise: false
        )
        path.addLine(to: pt(212.5, 112))
        path.closeSubpath()

        return path
    }
}

/// Neutral duotone placeholder icons centered inside fallback covers (`C-11.1 Cover`).
enum AppCoverPlaceholderIcon: Equatable, Sendable {
    case video
    case folder
    case excerpt
}

/// Renders one of the three neutral duotone cover placeholder icons reusing
/// the 256x256 duotone icon shapes with the Library Media placeholder tokens.
struct AppCoverPlaceholderIconView: View {
    let icon: AppCoverPlaceholderIcon
    var size: CGFloat = WorkbenchControlMetrics.redesignLibraryCoverPlaceholderIconSize

    var body: some View {
        Group {
            switch icon {
            case .video:
                ZStack {
                    AccentDuotoneMediaRectShape()
                        .fill(WorkbenchRedesignColors.libraryCoverPlaceholderIconBase)

                    AccentDuotonePlayTriangleShape()
                        .fill(WorkbenchRedesignColors.libraryCoverPlaceholderIconForeground)
                }
            case .folder:
                ZStack {
                    AccentDuotoneFolderTabShape()
                        .fill(WorkbenchRedesignColors.libraryCoverPlaceholderIconMid)

                    AccentDuotoneFolderBodyShape()
                        .fill(WorkbenchRedesignColors.libraryCoverPlaceholderIconBase)
                }
            case .excerpt:
                AccentDuotoneExcerptBookmarkShape()
                    .fill(WorkbenchRedesignColors.libraryCoverPlaceholderIconMid)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Duotone large icons dedicated to `C-09.2 Empty State` across Workbench
/// pages, Dialogs, Playback Overlay, and Command Panel (`search-hint`,
/// `collage-hint`, `excerpt-hint`, `folder-hint`, and `task-check` use the
/// system accent palette; the other 9 empty/unavailable icons use the neutral
/// gray palette).
enum AppEmptyStateIcon: String, CaseIterable, Sendable {
    case searchHint = "search-hint"
    case collageHint = "collage-hint"
    case excerptHint = "excerpt-hint"
    case folderHint = "folder-hint"
    case searchNoResults = "search-no-results"
    case video = "video"
    case excerpt = "excerpt"
    case folder = "folder"
    case folderQuestion = "folder-question"
    case videoQuestion = "video-question"
    case excerptQuestion = "excerpt-question"
    case subtitleQuestion = "subtitle-question"
    case taskCheck = "task-check"
    case taskCross = "task-cross"
}

enum AppEmptyStateIconMetrics {
    static let iconSize = WorkbenchControlMetrics.redesignEmptyStateIconSize
    static let iconToTextGap = WorkbenchControlMetrics.redesignEmptyStateIconToTextGap
    static let searchCardOpacity = WorkbenchControlMetrics.redesignEmptyIconSearchCardOpacity
    static let collageBackOpacity = WorkbenchControlMetrics.redesignEmptyIconCollageBackOpacity
    static let searchLineOpacity = WorkbenchControlMetrics.redesignEmptyIconSearchLineOpacity
    static let magnifierFillOpacity = WorkbenchControlMetrics.redesignEmptyIconMagnifierFillOpacity
    static let badgeFillOpacity = WorkbenchControlMetrics.redesignEmptyIconBadgeFillOpacity
    static let baseOpacity = WorkbenchControlMetrics.redesignEmptyIconBaseOpacity
    static let midOpacity = WorkbenchControlMetrics.redesignEmptyIconMidOpacity
    static let foregroundOpacity = WorkbenchControlMetrics.redesignEmptyIconForegroundOpacity
}

struct AppEmptyStateIconView: View {
    let icon: AppEmptyStateIcon
    var size: CGFloat = WorkbenchControlMetrics.redesignEmptyStateIconSize

    private var s: CGFloat {
        size / 256.0
    }

    var body: some View {
        Group {
            switch icon {
            case .searchHint:
                searchHintIconView
            case .collageHint:
                collageHintIconView
            case .excerptHint:
                excerptHintIconView
            case .folderHint:
                folderHintIconView
            case .searchNoResults:
                searchNoResultsIconView
            case .video:
                videoIconView
            case .excerpt:
                excerptIconView
            case .folder:
                folderIconView
            case .folderQuestion:
                folderQuestionIconView
            case .videoQuestion:
                videoQuestionIconView
            case .excerptQuestion:
                excerptQuestionIconView
            case .subtitleQuestion:
                subtitleQuestionIconView
            case .taskCheck:
                taskCheckIconView
            case .taskCross:
                taskCrossIconView
            }
        }
        .frame(width: size, height: size)
    }

    private var searchHintIconView: some View {
        ZStack {
            AccentDuotoneSearchCardShape()
                .fill(WorkbenchRedesignColors.emptyIconSearchCard)

            AccentDuotoneSearchHintLinesShape()
                .stroke(
                    WorkbenchRedesignColors.emptyIconSearchLine,
                    style: StrokeStyle(lineWidth: 15 * s, lineCap: .round)
                )

            searchMagnifierKnockoutAndForeground(
                lensFill: WorkbenchRedesignColors.emptyIconMagnifierFill,
                foreground: WorkbenchRedesignColors.cardIconAccentForeground
            )
        }
        .compositingGroup()
    }

    private var collageHintIconView: some View {
        ZStack {
            AccentDuotoneCollageBackCardShape()
                .fill(WorkbenchRedesignColors.emptyIconCollageBack)

            AccentDuotoneCollageFrontKnockoutShape()
                .fill(Color.black)
                .blendMode(.destinationOut)

            AccentDuotoneCollageFrontCardShape()
                .fill(WorkbenchRedesignColors.emptyIconSearchCard)

            AccentDuotoneCircleShape(cx: 114, cy: 78, radius: 18)
                .fill(WorkbenchRedesignColors.cardIconAccentForeground)

            AccentDuotoneCollageMountainShape()
                .fill(WorkbenchRedesignColors.cardIconAccentForeground)
                .clipShape(AccentDuotoneCollageFrontCardShape())
        }
        .compositingGroup()
    }

    private var searchNoResultsIconView: some View {
        ZStack {
            AccentDuotoneSearchCardShape()
                .fill(WorkbenchRedesignColors.emptyIconBase)

            AccentDuotoneSearchNoResultsCrossShape()
                .stroke(
                    WorkbenchRedesignColors.emptyIconForeground,
                    style: StrokeStyle(lineWidth: 16 * s, lineCap: .round)
                )

            searchMagnifierKnockoutAndForeground(
                lensFill: WorkbenchRedesignColors.emptyIconBadgeFill,
                foreground: WorkbenchRedesignColors.emptyIconForeground
            )
        }
        .compositingGroup()
    }

    @ViewBuilder
    private func searchMagnifierKnockoutAndForeground(
        lensFill: Color,
        foreground: Color
    ) -> some View {
        AccentDuotoneCircleShape(cx: 172, cy: 168, radius: 52)
            .fill(Color.black)
            .blendMode(.destinationOut)

        AccentDuotoneLineSegmentShape(x1: 208, y1: 204, x2: 234, y2: 230)
            .stroke(
                Color.black,
                style: StrokeStyle(lineWidth: 34 * s, lineCap: .round)
            )
            .blendMode(.destinationOut)

        AccentDuotoneCircleShape(cx: 172, cy: 168, radius: 36)
            .fill(lensFill)

        AccentDuotoneCircleShape(cx: 172, cy: 168, radius: 36)
            .stroke(
                foreground,
                lineWidth: 16 * s
            )

        AccentDuotoneLineSegmentShape(x1: 199, y1: 195, x2: 228, y2: 224)
            .stroke(
                foreground,
                style: StrokeStyle(lineWidth: 18 * s, lineCap: .round)
            )
    }

    private var videoIconView: some View {
        ZStack {
            AccentDuotoneMediaRectShape()
                .fill(WorkbenchRedesignColors.emptyIconBase)

            AccentDuotonePlayTriangleShape()
                .fill(WorkbenchRedesignColors.emptyIconForeground)
        }
    }

    private var excerptHintIconView: some View {
        AccentDuotoneExcerptBookmarkShape()
            .fill(WorkbenchRedesignColors.emptyIconCollageBack)
    }

    private var folderHintIconView: some View {
        ZStack {
            AccentDuotoneFolderTabShape()
                .fill(WorkbenchRedesignColors.cardIconAccentFolderTab)

            AccentDuotoneFolderBodyShape()
                .fill(WorkbenchRedesignColors.cardIconAccentBase)
        }
    }

    private var excerptIconView: some View {
        AccentDuotoneExcerptBookmarkShape()
            .fill(WorkbenchRedesignColors.emptyIconMid)
    }

    private var folderIconView: some View {
        ZStack {
            AccentDuotoneFolderTabShape()
                .fill(WorkbenchRedesignColors.emptyIconMid)

            AccentDuotoneFolderBodyShape()
                .fill(WorkbenchRedesignColors.emptyIconBase)
        }
    }

    private var folderQuestionIconView: some View {
        ZStack {
            AccentDuotoneFolderTabShape()
                .fill(WorkbenchRedesignColors.emptyIconMid)

            AccentDuotoneFolderBodyShape()
                .fill(WorkbenchRedesignColors.emptyIconBase)

            circledQuestionBadge(cx: 184, cy: 176)
        }
        .compositingGroup()
    }

    private var videoQuestionIconView: some View {
        ZStack {
            AccentDuotoneMediaRectShape()
                .fill(WorkbenchRedesignColors.emptyIconBase)

            AccentDuotonePlayTriangleShape()
                .fill(WorkbenchRedesignColors.emptyIconForeground)

            circledQuestionBadge(cx: 184, cy: 176)
        }
        .compositingGroup()
    }

    private var excerptQuestionIconView: some View {
        ZStack {
            AccentDuotoneExcerptBookmarkShape()
                .fill(WorkbenchRedesignColors.emptyIconMid)

            circledQuestionBadge(cx: 198, cy: 176)
        }
        .compositingGroup()
    }

    private var subtitleQuestionIconView: some View {
        ZStack {
            AccentDuotoneMediaRectShape()
                .fill(WorkbenchRedesignColors.emptyIconBase)

            AccentDuotoneSubtitleBarsShape()
                .stroke(
                    WorkbenchRedesignColors.emptyIconForeground,
                    style: StrokeStyle(lineWidth: 20 * s, lineCap: .round)
                )

            circledQuestionBadge(cx: 184, cy: 176)
        }
        .compositingGroup()
    }

    private var taskCheckIconView: some View {
        ZStack {
            EmptyStateTaskCardShape()
                .fill(WorkbenchRedesignColors.cardIconAccentBase)

            EmptyStateTaskCheckShape()
                .stroke(
                    WorkbenchRedesignColors.cardIconAccentForeground,
                    style: StrokeStyle(lineWidth: 15.5 * s, lineCap: .round, lineJoin: .round)
                )
        }
    }

    private var taskCrossIconView: some View {
        ZStack {
            EmptyStateTaskCardShape()
                .fill(WorkbenchRedesignColors.emptyIconBase)

            EmptyStateTaskCrossShape()
                .stroke(
                    WorkbenchRedesignColors.emptyIconForeground,
                    style: StrokeStyle(lineWidth: 15.5 * s, lineCap: .round, lineJoin: .round)
                )
        }
    }

    @ViewBuilder
    private func circledQuestionBadge(cx: CGFloat, cy: CGFloat) -> some View {
        AccentDuotoneCircleShape(cx: cx, cy: cy, radius: 52)
            .fill(Color.black)
            .blendMode(.destinationOut)

        AccentDuotoneCircleShape(cx: cx, cy: cy, radius: 40)
            .fill(WorkbenchRedesignColors.emptyIconBadgeFill)

        AccentDuotoneCircleShape(cx: cx, cy: cy, radius: 40)
            .stroke(
                WorkbenchRedesignColors.emptyIconForeground,
                lineWidth: 8.5 * s
            )

        AccentDuotoneQuestionMarkCurveShape(cx: cx, cy: cy)
            .stroke(
                WorkbenchRedesignColors.emptyIconForeground,
                style: StrokeStyle(
                    lineWidth: 8.5 * s,
                    lineCap: .round,
                    lineJoin: .round
                )
            )

        AccentDuotoneCircleShape(cx: cx, cy: cy + 21.67, radius: 4.6)
            .fill(WorkbenchRedesignColors.emptyIconForeground)
    }
}

private struct AccentDuotoneSearchCardShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let cardRect = CGRect(
            x: rect.minX + 24 * s,
            y: rect.minY + 28 * s,
            width: 188 * s,
            height: 184 * s
        )
        return Path(roundedRect: cardRect, cornerRadius: 34 * s, style: .circular)
    }
}

private struct AccentDuotoneCollageBackCardShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let cardRect = CGRect(
            x: rect.minX + 24 * s,
            y: rect.minY + 64 * s,
            width: 168 * s,
            height: 168 * s
        )
        return Path(roundedRect: cardRect, cornerRadius: 28 * s, style: .circular)
    }
}

private struct AccentDuotoneCollageFrontKnockoutShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let knockoutRect = CGRect(
            x: rect.minX + 52 * s,
            y: rect.minY + 16 * s,
            width: 188 * s,
            height: 188 * s
        )
        return Path(roundedRect: knockoutRect, cornerRadius: 38 * s, style: .circular)
    }
}

private struct AccentDuotoneCollageFrontCardShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let cardRect = CGRect(
            x: rect.minX + 64 * s,
            y: rect.minY + 28 * s,
            width: 168 * s,
            height: 168 * s
        )
        return Path(roundedRect: cardRect, cornerRadius: 28 * s, style: .circular)
    }
}

private struct AccentDuotoneCollageMountainShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(84, 196))
        path.addLine(to: pt(164, 116))
        path.addCurve(
            to: pt(188, 116),
            control1: pt(170.6, 109.4),
            control2: pt(181.4, 109.4)
        )
        path.addLine(to: pt(232, 160))
        path.addLine(to: pt(232, 196))
        path.addLine(to: pt(84, 196))
        path.closeSubpath()
        return path
    }
}

private struct AccentDuotoneSearchHintLinesShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(58, 74))
        path.addLine(to: pt(96, 74))
        path.move(to: pt(120, 74))
        path.addLine(to: pt(176, 74))
        path.move(to: pt(58, 112))
        path.addLine(to: pt(156, 112))
        path.move(to: pt(58, 150))
        path.addLine(to: pt(114, 150))
        path.move(to: pt(58, 184))
        path.addLine(to: pt(88, 184))
        return path
    }
}

private struct AccentDuotoneSearchNoResultsCrossShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(71, 71))
        path.addLine(to: pt(113, 113))
        path.move(to: pt(113, 71))
        path.addLine(to: pt(71, 113))
        return path
    }
}

private struct AccentDuotoneCircleShape: Shape {
    let cx: CGFloat
    let cy: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let circleRect = CGRect(
            x: rect.minX + (cx - radius) * s,
            y: rect.minY + (cy - radius) * s,
            width: radius * 2 * s,
            height: radius * 2 * s
        )
        return Path(ellipseIn: circleRect)
    }
}

private struct AccentDuotoneLineSegmentShape: Shape {
    let x1: CGFloat
    let y1: CGFloat
    let x2: CGFloat
    let y2: CGFloat

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + x1 * s, y: rect.minY + y1 * s))
        path.addLine(to: CGPoint(x: rect.minX + x2 * s, y: rect.minY + y2 * s))
        return path
    }
}

private struct AccentDuotoneExcerptBookmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(52, 56))
        path.addCurve(
            to: pt(80, 28),
            control1: pt(52, 40.536),
            control2: pt(64.536, 28)
        )
        path.addLine(to: pt(176, 28))
        path.addCurve(
            to: pt(204, 56),
            control1: pt(191.464, 28),
            control2: pt(204, 40.536)
        )
        path.addLine(to: pt(204, 214))
        path.addCurve(
            to: pt(194.6, 218.9),
            control1: pt(204, 218.8),
            control2: pt(198.6, 221.6)
        )
        path.addLine(to: pt(128, 174))
        path.addLine(to: pt(61.4, 218.9))
        path.addCurve(
            to: pt(52, 214),
            control1: pt(57.4, 221.6),
            control2: pt(52, 218.8)
        )
        path.closeSubpath()
        return path
    }
}

private struct EmptyStateTaskCardShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let cardRect = CGRect(
            x: rect.minX + 28 * s,
            y: rect.minY + 28 * s,
            width: 200 * s,
            height: 200 * s
        )
        return Path(roundedRect: cardRect, cornerRadius: 34 * s, style: .circular)
    }
}

private struct EmptyStateTaskCheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(84, 132))
        path.addLine(to: pt(112, 160))
        path.addLine(to: pt(172, 100))
        return path
    }
}

private struct EmptyStateTaskCrossShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(92, 92))
        path.addLine(to: pt(164, 164))
        path.move(to: pt(164, 92))
        path.addLine(to: pt(92, 164))
        return path
    }
}

private struct AccentDuotoneQuestionMarkCurveShape: Shape {
    let cx: CGFloat
    let cy: CGFloat

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }

        var path = Path()
        path.move(to: pt(cx, cy + 6.67))
        path.addLine(to: pt(cx, cy + 3.34))
        path.addCurve(
            to: pt(cx + 13.33, cy - 8.33),
            control1: pt(cx + 7.36, cy + 3.34),
            control2: pt(cx + 13.33, cy - 1.89)
        )
        path.addCurve(
            to: pt(cx, cy - 20.0),
            control1: pt(cx + 13.33, cy - 14.77),
            control2: pt(cx + 7.36, cy - 20.0)
        )
        path.addCurve(
            to: pt(cx - 13.33, cy - 8.33),
            control1: pt(cx - 7.36, cy - 20.0),
            control2: pt(cx - 13.33, cy - 14.77)
        )
        path.addLine(to: pt(cx - 13.33, cy - 6.66))
        return path
    }
}


