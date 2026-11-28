import SwiftUI

enum PixelDuckPaletteMode: Sendable, Equatable {
    case fullColor
    case gameboyLcd
}

/// Renders the exact 28x20 pixel-art Microduck head from upstream `robotctl`.
struct PixelDuckHeadView: View {
    var moodKey: String = "healthy"
    var paletteMode: PixelDuckPaletteMode = .fullColor
    var isAnimated: Bool = true
    var size: CGSize = CGSize(width: 112, height: 80)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let headRows: [String] = [
        "......GGccccccggddddddd.....",
        "....GcCCCCCCGgddgggggggdd...",
        "...cCCCCCCCGddgggdddgggggd..",
        "..GCCCCCCCGddggdbOOOodggggd.",
        ".gcccCCCCcgdgggoOo#bRoggggd.",
        ".ccccccccGdgggdOo#dgbOdgggd.",
        "gccccccccgggggbOb##g#ob##ggd",
        "GdbdcccccgggggbRb####Rb##ggd",
        "gbr#ccccGdggggdoo###bOdggggd",
        "gbbbGcccgdggggdbObbbOogggggd",
        "gbrbccccgdgggggdboOOoggggggd",
        "rbrbgcccggggggggddddddddddbb",
        "rrRrroggdddddbbboorrRRRRRRRr",
        "brRrrrrrrRRRRRRRrrrrrrbbdgd.",
        "..rrbrrbbbbbbbbdddddddddd...",
        "...rrrdddlllllLLLLLLLLLLld..",
        "....rrdLLLLLLLLLLLLLLLLlLdb.",
        ".....rrdllllllldddddbbbbbrro",
        "......rrbbrrrrrRRRRRRRRRRRR.",
        ".......rRRRRRRRRrrrooo......"
    ]

    var body: some View {
        Group {
            if isAnimated && !reduceMotion {
                TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
                    let phase = timeline.date.timeIntervalSinceReferenceDate
                    let cycle = phase.truncatingRemainder(dividingBy: 4.5)
                    let isBlinking = cycle > 4.2
                    headCanvas(isBlinking: isBlinking, pulsePhase: phase)
                }
            } else {
                headCanvas(isBlinking: false, pulsePhase: 0)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    private func headCanvas(isBlinking: Bool, pulsePhase: TimeInterval) -> some View {
        Canvas { context, canvasSize in
            let cols = 28
            let rows = 20
            let cellW = canvasSize.width / CGFloat(cols)
            let cellH = canvasSize.height / CGFloat(rows)

            if paletteMode == .gameboyLcd {
                context.fill(
                    Path(CGRect(origin: .zero, size: canvasSize)),
                    with: .color(Color(hex: 0x9bbc0f))
                )
            }

            for (y, row) in Self.headRows.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard var color = pixelColor(for: ch) else { continue }

                    // Subtle camera aperture blink across lens core rows 5...8, cols 15...21
                    if isBlinking && y >= 5 && y <= 8 && x >= 16 && x <= 20 && ch == "#" {
                        color = paletteMode == .gameboyLcd
                            ? Color(hex: 0x8bac0f)
                            : Color(red: 150/255, green: 150/255, blue: 152/255)
                    }

                    let rect = CGRect(
                        x: CGFloat(x) * cellW,
                        y: CGFloat(y) * cellH,
                        width: cellW + 0.35,
                        height: cellH + 0.35
                    )
                    context.fill(Path(rect), with: .color(color))
                }
            }

            if paletteMode == .fullColor {
                drawMoodAccents(context: &context, size: canvasSize, phase: pulsePhase)
            }
        }
    }

    private func drawMoodAccents(context: inout GraphicsContext, size: CGSize, phase: TimeInterval) {
        let pulse = 0.45 + 0.45 * sin(phase * 3.0)
        switch moodKey {
        case "hot":
            let color = QuackTheme.dangerRed.opacity(0.65 * pulse)
            let p1 = CGRect(x: size.width * 0.85, y: size.height * 0.14, width: 5, height: 5)
            let p2 = CGRect(x: size.width * 0.78, y: size.height * 0.05, width: 4, height: 4)
            context.fill(Path(ellipseIn: p1), with: .color(color))
            context.fill(Path(ellipseIn: p2), with: .color(QuackTheme.warnYellow.opacity(0.75 * pulse)))
        case "vet":
            let color = QuackTheme.warnYellow.opacity(0.8 * pulse)
            let p1 = CGRect(x: size.width * 0.86, y: size.height * 0.12, width: 6, height: 6)
            context.fill(Path(ellipseIn: p1), with: .color(color))
        case "healthy", "globetrotter", "egg":
            let color = QuackTheme.acidCyan.opacity(0.75 * pulse)
            let p1 = CGRect(x: size.width * 0.88, y: size.height * 0.14, width: 4, height: 4)
            context.fill(Path(ellipseIn: p1), with: .color(color))
        default:
            break
        }
    }

    private func pixelColor(for ch: Character) -> Color? {
        switch paletteMode {
        case .fullColor:
            switch ch {
            case "#": return Color(red: 26/255, green: 22/255, blue: 22/255)
            case "C": return Color(red: 234/255, green: 227/255, blue: 212/255)
            case "c": return Color(red: 204/255, green: 196/255, blue: 178/255)
            case "G": return Color(red: 180/255, green: 180/255, blue: 182/255)
            case "g": return Color(red: 150/255, green: 150/255, blue: 152/255)
            case "d": return Color(red: 112/255, green: 112/255, blue: 116/255)
            case "O": return Color(red: 238/255, green: 142/255, blue: 42/255)
            case "o": return Color(red: 176/255, green: 96/255, blue: 40/255)
            case "R": return Color(red: 222/255, green: 94/255, blue: 40/255)
            case "r": return Color(red: 160/255, green: 62/255, blue: 30/255)
            case "b": return Color(red: 104/255, green: 44/255, blue: 24/255)
            case "L": return Color(red: 192/255, green: 176/255, blue: 210/255)
            case "l": return Color(red: 150/255, green: 134/255, blue: 162/255)
            default: return nil
            }
        case .gameboyLcd:
            switch ch {
            case "#", "b", "r": return Color(hex: 0x0f380f)
            case "d", "g", "o", "l": return Color(hex: 0x306230)
            case "G", "c", "O", "R", "L": return Color(hex: 0x8bac0f)
            case "C": return Color(hex: 0x9bbc0f)
            default: return nil
            }
        }
    }
}
