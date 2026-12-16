import SwiftUI

// MARK: - Dynamic Island Surface & Zero-Idle-CPU Specular Rim

enum IslandGlowMood: Equatable {
    case idle
    case working
    case success
    case error
    case listening
}

struct DynamicIslandContainer<Content: View>: View {
    let isCapsule: Bool
    let mood: IslandGlowMood
    let showMascot: Bool
    let runwayWidth: CGFloat
    let skin: AppSkin
    @ViewBuilder let content: () -> Content

    @State private var workingAngle: Double = 0

    var body: some View {
        let cornerRadius: CGFloat = isCapsule ? 19 : 18
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        VStack(spacing: 0) {
            if showMascot {
                ClaudeMascotRunwayView(mood: mood, trackWidth: runwayWidth)
                    .frame(width: runwayWidth, height: 22)
            }

            ZStack {
                // Pure GPU-composited piano-black surface (no NSVisualEffectView -> zero resize black-flash!)
                shape
                    .fill(
                        LinearGradient(
                            colors: [
                                skin.bgTop.opacity(0.97),
                                skin.bgBottom.opacity(0.98)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                content()
                    .clipShape(shape)

                // Soft outer ambient rim ring (lightweight double-stroke, zero offscreen .blur() pass!)
                if mood != .idle {
                    shape
                        .strokeBorder(activeRimStyle, lineWidth: 3.2)
                        .opacity(0.28)
                        .allowsHitTesting(false)
                }

                // Crisp 1.35px Dynamic Island Specular Border
                shape
                    .strokeBorder(activeRimStyle, lineWidth: mood == .idle ? 1.2 : 1.65)
                    .allowsHitTesting(false)
            }
            .shadow(color: shadowColor, radius: (mood == .working || mood == .listening) ? 11 : 8, x: 0, y: 4)
        }
        .animation(.easeInOut(duration: 0.22), value: skin)
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .padding(.top, showMascot ? 2 : 8)
        // ONLY run animation loop while actively translating! 0.0% CPU when idle!
        .task(id: mood) {
            guard mood == .working || mood == .listening else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000) // ~16fps smooth aurora, ultra-light CPU
                guard !Task.isCancelled else { break }
                workingAngle = (workingAngle + 14.0).truncatingRemainder(dividingBy: 360)
            }
        }
    }

    private var shadowColor: Color {
        switch mood {
        case .working:
            return skin.workingGlow.opacity(0.45)
        case .success:
            return Color(red: 0.16, green: 0.85, blue: 0.58).opacity(0.40)
        case .error:
            return Color(red: 0.95, green: 0.35, blue: 0.38).opacity(0.40)
        case .listening:
            return VoiceTheme.rose.opacity(0.48)
        case .idle:
            return Color.black.opacity(0.50)
        }
    }

    private var activeRimStyle: AnyShapeStyle {
        switch mood {
        case .working:
            return AnyShapeStyle(
                AngularGradient(
                    gradient: Gradient(colors: skin.workingColors),
                    center: .center,
                    angle: .degrees(workingAngle)
                )
            )
        case .success:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.22, green: 0.94, blue: 0.68),
                        Color(red: 0.14, green: 0.72, blue: 0.54)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .error:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.98, green: 0.42, blue: 0.42),
                        Color(red: 0.90, green: 0.28, blue: 0.32)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .listening:
            return AnyShapeStyle(
                AngularGradient(
                    gradient: Gradient(colors: VoiceTheme.rimColors),
                    center: .center,
                    angle: .degrees(workingAngle)
                )
            )
        case .idle:
            // Static high-craft Dynamic Island specular bezel, colored by the active skin
            return AnyShapeStyle(
                LinearGradient(
                    colors: skin.rimIdleColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
    }
}

// MARK: - Ultra-Low-Power Pixel Claude Code Mascot Duo ("Clawd" + Baby Mini-Crab)

struct ClaudeMascotRunwayView: View {
    let mood: IslandGlowMood
    let trackWidth: CGFloat

    @State private var posX: CGFloat = 56
    @State private var miniPosX: CGFloat = 34
    @State private var direction: CGFloat = 1
    @State private var walkTick: Int = 0
    @State private var isBlinking: Bool = false
    @State private var isSleeping: Bool = false
    @State private var jumpOffset: CGFloat = 0
    @State private var wakeGeneration: Int = 0

    private var minX: CGFloat { 26 }
    private var maxX: CGFloat { max(42, trackWidth - 30) }

    var body: some View {
        Canvas { context, size in
            let groundY = size.height - 1.0

            drawMiniClawd(
                in: &context,
                centerX: miniPosX,
                groundY: groundY,
                stepPhase: (walkTick + 1) % 2,
                sleeping: isSleeping
            )

            drawMainClawd(
                in: &context,
                centerX: posX,
                groundY: groundY - jumpOffset,
                stepPhase: walkTick % 2,
                armsUp: mood == .working || mood == .success || jumpOffset > 0,
                blinking: isBlinking || isSleeping,
                facingRight: direction >= 0
            )

            if mood == .working {
                drawSparkle(
                    in: &context,
                    x: posX + (direction * 11),
                    y: groundY - 19 - CGFloat(walkTick % 2),
                    color: Color(red: 0.99, green: 0.78, blue: 0.32)
                )
            } else if mood == .success || jumpOffset > 1 {
                drawSparkle(
                    in: &context,
                    x: posX,
                    y: groundY - 21 - jumpOffset,
                    color: Color(red: 0.22, green: 0.92, blue: 0.64)
                )
            } else if isSleeping {
                let zText = Text("zZ").font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.45))
                context.draw(zText, at: CGPoint(x: posX + 13, y: groundY - 16))
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering && isSleeping {
                wakeUp(hop: false)
            }
        }
        .onTapGesture {
            wakeUp(hop: true)
        }
        .help("Claude Code 像素小螃蟹 Clawd（点击跳跃互动，闲置自动打盹 0% CPU）")
        .onChange(of: mood) { _, newMood in
            wakeUp(hop: newMood == .success)
        }
        .onChange(of: trackWidth) { _, newWidth in
            let clampedMax = max(42, newWidth - 30)
            if posX > clampedMax { posX = clampedMax }
            if miniPosX > clampedMax { miniPosX = max(minX, posX - 20) }
        }
        // Self-stopping task loop: runs ONLY while awake/working, then stops completely (0.0% CPU when napping!)
        .task(id: "\(mood)-\(wakeGeneration)") {
            isSleeping = false
            var idleSteps = 0
            let maxIdleStepsBeforeNap = 45 // ~14 seconds of gentle strolling, then 0-CPU nap

            while !Task.isCancelled {
                let intervalNs: UInt64 = (mood == .working) ? 110_000_000 : 300_000_000
                try? await Task.sleep(nanoseconds: intervalNs)
                guard !Task.isCancelled else { break }

                walkTick &+= 1

                if jumpOffset > 0 {
                    jumpOffset = max(0, jumpOffset - 2.8)
                }

                isBlinking = (walkTick % 13 == 0)

                let stepDist: CGFloat = (mood == .working) ? 4.2 : 2.2
                var nextX = posX + direction * stepDist
                if nextX >= maxX {
                    nextX = maxX
                    direction = -1
                } else if nextX <= minX {
                    nextX = minX
                    direction = 1
                }
                posX = nextX

                let desiredMini = max(minX - 6, min(maxX + 6, posX - direction * 20))
                miniPosX += (desiredMini - miniPosX) * 0.35

                if mood == .idle {
                    idleSteps += 1
                    if idleSteps >= maxIdleStepsBeforeNap && jumpOffset == 0 {
                        isSleeping = true
                        isBlinking = true
                        break // Exit loop completely -> 0 timers running, 0.0% CPU!
                    }
                } else {
                    idleSteps = 0
                }
            }
        }
    }

    private func wakeUp(hop: Bool) {
        if hop {
            jumpOffset = 5.5
        }
        isSleeping = false
        wakeGeneration &+= 1
    }

    private func drawMainClawd(
        in context: inout GraphicsContext,
        centerX: CGFloat,
        groundY: CGFloat,
        stepPhase: Int,
        armsUp: Bool,
        blinking: Bool,
        facingRight: Bool
    ) {
        let px: CGFloat = 2.0
        let body = Color(red: 0.87, green: 0.47, blue: 0.35)
        let hi   = Color(red: 0.95, green: 0.63, blue: 0.52)
        let sh   = Color(red: 0.69, green: 0.33, blue: 0.23)
        let eye  = Color(red: 0.08, green: 0.08, blue: 0.11)

        let armRowTop = armsUp ? 1 : 3
        let armRowTip = armsUp ? 0 : 2
        let eyeShift = facingRight ? 1 : 0

        var grid = Array(repeating: Array<Color?>(repeating: nil, count: 13), count: 8)

        for c in 3...9 { grid[0][c] = hi }
        for c in 2...10 { grid[1][c] = body }
        grid[1][2] = hi

        for r in 2...5 {
            for c in 2...10 {
                grid[r][c] = (r == 5) ? sh : body
            }
        }

        grid[armRowTop][1] = body
        grid[armRowTop][11] = body
        grid[armRowTip][0] = hi
        grid[armRowTip][12] = hi

        let leftEyeCol = 4 + eyeShift
        let rightEyeCol = 7 + eyeShift
        if blinking {
            grid[3][leftEyeCol] = eye
            grid[3][rightEyeCol] = eye
        } else {
            grid[2][leftEyeCol] = eye
            grid[3][leftEyeCol] = eye
            grid[2][rightEyeCol] = eye
            grid[3][rightEyeCol] = eye
        }

        let legCols = [3, 5, 7, 9]
        for (idx, lc) in legCols.enumerated() {
            grid[6][lc] = body
            if ((idx + stepPhase) % 2 == 0) || blinking {
                grid[7][lc] = sh
            }
        }

        let startX = round(centerX - (13.0 * px) / 2.0)
        let startY = round(groundY - 8.0 * px)

        for r in 0..<8 {
            for c in 0..<13 {
                if let color = grid[r][c] {
                    let rect = CGRect(
                        x: startX + CGFloat(c) * px,
                        y: startY + CGFloat(r) * px,
                        width: px,
                        height: px
                    )
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
    }

    private func drawMiniClawd(
        in context: inout GraphicsContext,
        centerX: CGFloat,
        groundY: CGFloat,
        stepPhase: Int,
        sleeping: Bool
    ) {
        let px: CGFloat = 1.6
        let body = Color(red: 0.90, green: 0.53, blue: 0.41)
        let sh   = Color(red: 0.70, green: 0.35, blue: 0.25)
        let eye  = Color(red: 0.08, green: 0.08, blue: 0.11)

        var grid = Array(repeating: Array<Color?>(repeating: nil, count: 7), count: 5)
        for c in 1...5 {
            grid[0][c] = body
            grid[1][c] = body
            grid[2][c] = body
            grid[3][c] = sh
        }
        grid[1][0] = body
        grid[1][6] = body

        if !sleeping {
            grid[1][2] = eye
            grid[1][4] = eye
        }

        grid[4][stepPhase == 0 ? 1 : 2] = sh
        grid[4][stepPhase == 0 ? 4 : 5] = sh

        let startX = round(centerX - (7.0 * px) / 2.0)
        let startY = round(groundY - 5.0 * px)

        for r in 0..<5 {
            for c in 0..<7 {
                if let color = grid[r][c] {
                    let rect = CGRect(
                        x: startX + CGFloat(c) * px,
                        y: startY + CGFloat(r) * px,
                        width: px,
                        height: px
                    )
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
    }

    private func drawSparkle(in context: inout GraphicsContext, x: CGFloat, y: CGFloat, color: Color) {
        let p: CGFloat = 1.8
        for (dx, dy) in [(0, -1), (-1, 0), (0, 0), (1, 0), (0, 1)] {
            let rect = CGRect(x: round(x) + CGFloat(dx) * p, y: round(y) + CGFloat(dy) * p, width: p, height: p)
            context.fill(Path(rect), with: .color(color))
        }
    }
}
