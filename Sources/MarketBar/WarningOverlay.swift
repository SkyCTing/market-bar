import AppKit
import AVFoundation

/// 全屏红色抖动警告的动画参数。
///
/// 抽成纯函数是为了能单测「抖动不会越界」「闪烁在 0…1 之间」，
/// 不必真的开全屏窗口。
enum WarningAnimation {
    /// 心跳式闪烁的频率（每秒几次）。慢一点更有压迫感，太快像癫痫灯
    static let pulseRate: Double = 1.2
    /// 抖动的横向 / 纵向频率。两个方向取不同的值，轨迹才不会是一条斜线
    static let shakeFrequencyX: Double = 11
    static let shakeFrequencyY: Double = 14

    /// 0…1 的闪烁亮度
    static func pulse(at time: TimeInterval) -> Double {
        (sin(time * 2 * .pi * pulseRate) + 1) / 2
    }

    /// 画面内容的抖动偏移（点）。两个轴都严格落在 ±amplitude 之内
    static func jitter(at time: TimeInterval, amplitude: CGFloat) -> CGPoint {
        CGPoint(
            x: sin(time * shakeFrequencyX) * amplitude,
            y: sin(time * shakeFrequencyY) * amplitude * 0.65
        )
    }

    /// 警示条纹的滚动偏移（点）
    static func stripeOffset(at time: TimeInterval, period: CGFloat) -> CGFloat {
        let raw = time * Double(period) * 0.5
        return CGFloat(raw.truncatingRemainder(dividingBy: Double(period)))
    }
}

/// 电影里那种「Warning! Warning!」的英文播报。
/// 用系统自带的语音合成，不额外带音频文件。
enum WarningVoice {
    static let text = "Warning! Warning!"
    /// 简单干脆的系统合成音（macOS 自带的 Fred，经典 MacinTalk 机器人腔，
    /// 没有 Zarvox 那种回声）。不比默认的 Samantha 那么柔
    static let voiceIdentifier = "com.apple.speech.synthesis.voice.Fred"

    static func utterance() -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier)
            ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.4
        utterance.pitchMultiplier = 0.85
        utterance.volume = 1.0
        return utterance
    }
}

/// 全屏警告的警报声：程序合成的「wee-woo」双音警笛，循环播放。
///
/// 不依赖任何音频文件 —— 系统自带的 Sosumi 只是短促的「滴滴滴」，
/// 不像电影里的 warning。
enum WarningSound {
    static let sampleRate = 44100
    /// 一个循环的时长（两个完整的「wee-woo」）
    static let duration: Double = 1.2
    /// 单次扫频的周期
    static let sweepPeriod: Double = 0.6

    /// 生成 16-bit 单声道 PCM 的 WAV 数据。纯函数，便于单测
    static func sirenWAV() -> Data {
        let sampleCount = Int(Double(sampleRate) * duration)
        let dataSize = sampleCount * 2

        var data = Data(capacity: 44 + dataSize)
        func appendString(_ text: String) { data.append(contentsOf: Array(text.utf8)) }
        func appendUInt32(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        func appendUInt16(_ value: UInt16) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }

        appendString("RIFF")
        appendUInt32(UInt32(36 + dataSize))
        appendString("WAVE")
        appendString("fmt ")
        appendUInt32(16)
        appendUInt16(1)                                  // PCM
        appendUInt16(1)                                  // 单声道
        appendUInt32(UInt32(sampleRate))
        appendUInt32(UInt32(sampleRate * 2))             // byte rate
        appendUInt16(2)                                  // block align
        appendUInt16(16)                                 // bits per sample
        appendString("data")
        appendUInt32(UInt32(dataSize))

        var phase = 0.0
        let fadeSamples = max(1, sampleRate / 200)       // 5ms 淡入淡出，循环接缝不咔哒
        for index in 0 ..< sampleCount {
            let t = Double(index) / Double(sampleRate)
            // 每次扫频 650Hz → 1000Hz → 650Hz，形成警笛的「wee-woo」
            let cycle = t.truncatingRemainder(dividingBy: sweepPeriod) / sweepPeriod
            let frequency = 650 + 350 * sin(.pi * cycle)
            phase += 2 * .pi * frequency / Double(sampleRate)
            // 加一点三次谐波，笔记本小喇叭上也够响
            var sample = sin(phase) + 0.22 * sin(3 * phase)
            let fadeIn = min(1.0, Double(index) / Double(fadeSamples))
            let fadeOut = min(1.0, Double(sampleCount - 1 - index) / Double(fadeSamples))
            sample *= 0.32 * min(fadeIn, fadeOut)
            let int16 = Int16(max(-1, min(1, sample)) * Double(Int16.max))
            appendUInt16(UInt16(bitPattern: int16))
        }
        return data
    }
}

/// 一扇铺满屏幕的警告窗。`NSPanel` + 非激活样式：不抢走别的 app 的激活状态，
/// 但能接收点击和 Esc。
@MainActor
private final class WarningOverlayWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// 画「WARNING」红屏抖动。背景始终铺满自己的 bounds，只有内容跟着时间抖，
/// 这样窗口边缘不会露出桌面。
@MainActor
final class WarningOverlayView: NSView {
    private let titleText: String
    private let bodyText: String
    /// 从警告出现算起的秒数（由控制器每帧传入）
    private var time: TimeInterval = 0

    /// 点击 / 按 Esc 时调用
    var onDismiss: (() -> Void)?

    init(frame: NSRect, title: String, body: String) {
        self.titleText = title
        self.bodyText = body
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 动画计时器每帧调一次，`time` 是从警告出现算起的秒数
    func set(time: TimeInterval) {
        self.time = time
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onDismiss?()
    }

    override func keyDown(with event: NSEvent) {
        // Esc / 回车 / 空格都能关；其它键忽略，免得误触
        switch event.keyCode {
        case 53, 36, 49:
            onDismiss?()
        default:
            break
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let bounds = self.bounds
        guard let context = NSGraphicsContext.current?.cgContext,
              bounds.width > 0, bounds.height > 0 else { return }
        let elapsed = max(0, time)
        let pulse = WarningAnimation.pulse(at: elapsed)

        // 抖动幅度按屏幕尺寸缩放：小屏幕上也不会看不见，大屏幕上不会抖出画面
        let amplitude = min(max(min(bounds.width, bounds.height) * 0.035, 16), 48)
        let jitter = WarningAnimation.jitter(at: elapsed, amplitude: amplitude)

        // 整幅画面（背景 + 边框 + 条纹 + 文字）一起抖。
        // 背景要画得比 bounds 大一圈，否则抖动时边缘会露出桌面
        context.saveGState()
        context.translateBy(x: jitter.x, y: jitter.y)
        let bleed = amplitude * 2
        let expanded = bounds.insetBy(dx: -bleed, dy: -bleed)

        // ── 背景：先压一层深色，再铺一层随脉冲明暗变化的红
        NSColor(calibratedWhite: 0.02, alpha: 0.98).setFill()
        expanded.fill()
        NSColor(calibratedRed: 0.85, green: 0.02, blue: 0.02, alpha: 0.28 + 0.44 * pulse).setFill()
        expanded.fill()

        let inset: CGFloat = 30
        let frameRect = bounds.insetBy(dx: inset, dy: inset)

        // 四边粗红框
        let framePath = NSBezierPath(rect: frameRect)
        framePath.lineWidth = 16
        NSColor(calibratedRed: 1.0, green: 0.16, blue: 0.1, alpha: 0.55 + 0.45 * pulse).setStroke()
        framePath.stroke()

        // 上下的斜纹警示带
        let bandHeight = min(54, bounds.height * 0.07)
        let period = max(36, bandHeight * 1.3)
        let offset = WarningAnimation.stripeOffset(at: elapsed, period: period)
        let topBand = NSRect(x: frameRect.minX + 16, y: frameRect.maxY - bandHeight, width: frameRect.width - 32, height: bandHeight)
        let bottomBand = NSRect(x: frameRect.minX + 16, y: frameRect.minY, width: frameRect.width - 32, height: bandHeight)
        drawHazardBand(in: topBand, period: period, offset: offset, pulse: pulse)
        drawHazardBand(in: bottomBand, period: period, offset: -offset, pulse: pulse)

        // ── 巨幅 WARNING
        let warningFont = NSFont.systemFont(
            ofSize: min(bounds.height * 0.19, bounds.width * 0.14),
            weight: .black
        )
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(calibratedRed: 1, green: 0.1, blue: 0.05, alpha: 0.95)
        shadow.shadowBlurRadius = 36
        shadow.shadowOffset = .zero
        let warningAttrs: [NSAttributedString.Key: Any] = [
            .font: warningFont,
            .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.72 + 0.28 * pulse),
            .kern: 10,
            .shadow: shadow,
        ]
        let warning = "WARNING" as NSString
        let warningSize = warning.size(withAttributes: warningAttrs)
        let warningRect = NSRect(
            x: (bounds.width - warningSize.width) / 2,
            y: bounds.midY - warningSize.height * 0.15,
            width: warningSize.width,
            height: warningSize.height
        )
        warning.draw(in: warningRect, withAttributes: warningAttrs)

        // ── 提醒正文（该喝水了 / 第 N 杯 · 今天 x/y）
        let titleFont = NSFont.systemFont(ofSize: min(bounds.height * 0.065, 76), weight: .bold)
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: NSColor.white,
        ]
        let title = (titleText.isEmpty ? "WARNING" : titleText) as NSString
        let titleSize = title.size(withAttributes: titleAttrs)
        let titleRect = NSRect(
            x: (bounds.width - titleSize.width) / 2,
            y: warningRect.minY - titleSize.height - bounds.height * 0.025,
            width: titleSize.width,
            height: titleSize.height
        )
        title.draw(in: titleRect, withAttributes: titleAttrs)

        if !bodyText.isEmpty {
            let bodyFont = NSFont.systemFont(ofSize: min(bounds.height * 0.045, 52), weight: .semibold)
            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: bodyFont,
                .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.92),
            ]
            let body = bodyText as NSString
            let bodySize = body.size(withAttributes: bodyAttrs)
            let bodyRect = NSRect(
                x: (bounds.width - bodySize.width) / 2,
                y: titleRect.minY - bodySize.height - bounds.height * 0.015,
                width: bodySize.width,
                height: bodySize.height
            )
            body.draw(in: bodyRect, withAttributes: bodyAttrs)
        }

        // ── 底部操作提示
        let hintAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.65),
        ]
        let hint = "点击任意处或按 Esc 关闭" as NSString
        let hintSize = hint.size(withAttributes: hintAttrs)
        let hintRect = NSRect(
            x: (bounds.width - hintSize.width) / 2,
            y: bottomBand.maxY + 18,
            width: hintSize.width,
            height: hintSize.height
        )
        hint.draw(in: hintRect, withAttributes: hintAttrs)

        context.restoreGState()
    }

    /// 红黑斜纹警示带
    private func drawHazardBand(in rect: NSRect, period: CGFloat, offset: CGFloat, pulse: Double) {
        guard rect.width > 0, rect.height > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()

        NSColor(calibratedWhite: 0.03, alpha: 0.92).setFill()
        rect.fill()

        NSColor(calibratedRed: 0.98, green: 0.1, blue: 0.06, alpha: 0.7 + 0.3 * pulse).setFill()
        let stripeWidth = period * 0.5
        var x = rect.minX - period * 2 - offset
        while x < rect.maxX + period * 2 {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: x, y: rect.minY))
            path.line(to: NSPoint(x: x + stripeWidth, y: rect.minY))
            path.line(to: NSPoint(x: x + stripeWidth + rect.height, y: rect.maxY))
            path.line(to: NSPoint(x: x + rect.height, y: rect.maxY))
            path.close()
            path.fill()
            x += period
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// 全屏红色抖动警告的窗口管理。同时铺满所有屏幕，任意地方点击或按 Esc 关闭。
@MainActor
final class WarningOverlayController {
    private(set) var isPresenting = false
    /// 方便测试检查「现在显示的是哪条」
    private(set) var presentedTitle = ""
    private(set) var presentedBody = ""

    private var windows: [NSWindow] = []
    private var views: [WarningOverlayView] = []
    private var timer: Timer?
    private var startedAt: TimeInterval = 0
    /// 循环播放的警报声，关闭时要停掉
    private var alarmSound: NSSound?
    /// 「Warning! Warning!」语音播报器与重复播报的定时器
    private var speechSynthesizer: AVSpeechSynthesizer?
    private var voiceTimer: Timer?
    /// 显示前保存的 kiosk 选项与前台 app，关闭时还原 ——
    /// macOS 27 上单靠窗口层级盖不住 Dock，必须借 `.hideDock`
    private var savedPresentationOptions: NSApplication.PresentationOptions?
    private var previousFrontmost: NSRunningApplication?

    /// 展示一条警告；已有警告会被替换掉
    func present(title: String, body: String) {
        dismiss()
        let now = ProcessInfo.processInfo.systemUptime
        startedAt = now
        presentedTitle = title
        presentedBody = body

        savedPresentationOptions = NSApp.presentationOptions
        previousFrontmost = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        NSApp.presentationOptions = NSApp.presentationOptions.union([.hideDock, .hideMenuBar])

        let screens = NSScreen.screens.isEmpty ? [NSScreen.main].compactMap { $0 } : NSScreen.screens
        for screen in screens {
            let frame = screen.frame
            let window = WarningOverlayWindow(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            // 盖过菜单栏和 Dock（screenSaver 级别在 macOS 27 上盖不住 Dock）
            window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false

            let view = WarningOverlayView(
                frame: NSRect(origin: .zero, size: frame.size),
                title: title,
                body: body
            )
            view.onDismiss = { [weak self] in self?.dismiss() }
            window.contentView = view
            window.setFrame(frame, display: true)
            window.orderFrontRegardless()
            windows.append(window)
            views.append(view)
        }
        isPresenting = true
        if let first = windows.first {
            first.makeKey()
            first.makeFirstResponder(views.first)
        }
        // 合成的警笛声循环响到被关掉，不只是开头响一下。
        // 音量压低一点，给语音播报让路
        let sound = NSSound(data: WarningSound.sirenWAV())
        sound?.volume = 0.45
        sound?.loops = true
        sound?.play()
        alarmSound = sound

        // 每隔几秒喊一遍 Warning! Warning!
        let synthesizer = AVSpeechSynthesizer()
        speechSynthesizer = synthesizer
        synthesizer.speak(WarningVoice.utterance())
        let voiceTimer = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let synthesizer = self.speechSynthesizer else { return }
                guard !synthesizer.isSpeaking else { return }
                synthesizer.speak(WarningVoice.utterance())
            }
        }
        RunLoop.main.add(voiceTimer, forMode: .common)
        self.voiceTimer = voiceTimer

        // 30fps 换抖动相位；用 common 模式，拖动菜单 / 滚动时也不停
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let elapsed = ProcessInfo.processInfo.systemUptime - self.startedAt
                for view in self.views { view.set(time: elapsed) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func dismiss() {
        timer?.invalidate()
        timer = nil
        alarmSound?.stop()
        alarmSound = nil
        voiceTimer?.invalidate()
        voiceTimer = nil
        speechSynthesizer?.stopSpeaking(at: .immediate)
        speechSynthesizer = nil
        for window in windows {
            window.orderOut(nil)
            window.close()
        }
        windows.removeAll()
        views.removeAll()
        isPresenting = false
        if let saved = savedPresentationOptions {
            NSApp.presentationOptions = saved
            savedPresentationOptions = nil
        }
        if let previous = previousFrontmost, previous != NSRunningApplication.current {
            previous.activate(options: [])
        }
        previousFrontmost = nil
    }
}
