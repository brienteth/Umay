import Cocoa
import WebKit
import Speech
import AVFoundation
import Accelerate
import Vision

// ============================================================================
// UMAY — ANINDA SÖZ KESME (BARGE-IN) + NATIVE APPLE VISION KAMERA ANALİZÖRÜ
// ============================================================================
// Çözülen 2 Kritik Donanım Sorunu:
// 1. ANINDA SÖZ KESME (VOICE BARGE-IN):
//    Önceden `if isUmayCurrentlySpeaking { return }` yüzünden Umay konuşurken
//    sizi hiç dinlemiyordu. Artık Umay konuşurken bile siz "Umay", "Dur", "Sus"
//    dediğinizde veya yüksek sesle araya girdiğinizde `/api/interrupt` çağrılır,
//    `afplay/say` o salise susturulur ve Umay hemen yeni emrinizi dinler!
// 2. NATIVE APPLE VISION KAMERA MOTORU (AVCaptureSession + Vision):
//    Tarayıcıdaki yavaş JS modeli yerine doğrudan M1 Apple Neural Engine (Vision)
//    ile kameradan:
//    - Kaç kişi olduğunu (`VNDetectFaceRectanglesRequest` + `VNDetectHumanRectanglesRequest`)
//    - El hareketini ve kaç parmak açık olduğunu (`VNDetectHumanHandPoseRequest`)
//    - Masadaki ve odadaki nesneleri (`VNClassifyImageRequest` -> Türkçe sözlükle)
//    gerçek zamanlı algılar ve `/api/vision_update` ile Umay'a bildirir!
// ============================================================================

let lockFilePath = "/tmp/umay_hud_window.lock"

func acquireSingletonLock() -> Bool {
    let fm = FileManager.default
    if fm.fileExists(atPath: lockFilePath) {
        if let pidStr = try? String(contentsOfFile: lockFilePath, encoding: .utf8),
           let oldPid = Int32(pidStr.trimmingCharacters(in: .whitespacesAndNewlines)) {
            if kill(oldPid, 0) == 0 && oldPid != getpid() {
                return false
            }
        }
    }
    try? "\(getpid())".write(toFile: lockFilePath, atomically: true, encoding: .utf8)
    return true
}

func createWavData(from samples: [Float], sampleRate: Int) -> Data {
    var pcm16 = [Int16](repeating: 0, count: samples.count)
    for i in 0..<samples.count {
        let clamped = max(-1.0, min(1.0, samples[i]))
        pcm16[i] = Int16(clamped * 32767.0)
    }
    let dataSize = Int32(pcm16.count * 2)
    let chunkSize = Int32(36 + dataSize)
    var header = Data()
    header.append("RIFF".data(using: .ascii)!)
    var cs = chunkSize.littleEndian
    header.append(Data(bytes: &cs, count: 4))
    header.append("WAVEfmt ".data(using: .ascii)!)
    var sub1Size: Int32 = 16
    header.append(Data(bytes: &sub1Size, count: 4))
    var audioFormat: Int16 = 1
    header.append(Data(bytes: &audioFormat, count: 2))
    var numChannels: Int16 = 1
    header.append(Data(bytes: &numChannels, count: 2))
    var sr32 = Int32(sampleRate).littleEndian
    header.append(Data(bytes: &sr32, count: 4))
    var byteRate = Int32(sampleRate * 2).littleEndian
    header.append(Data(bytes: &byteRate, count: 4))
    var blockAlign: Int16 = 2
    header.append(Data(bytes: &blockAlign, count: 2))
    var bitsPerSample: Int16 = 16
    header.append(Data(bytes: &bitsPerSample, count: 2))
    header.append("data".data(using: .ascii)!)
    var ds = dataSize.littleEndian
    header.append(Data(bytes: &ds, count: 4))

    pcm16.withUnsafeBufferPointer { ptr in
        header.append(UnsafeBufferPointer(start: UnsafeRawPointer(ptr.baseAddress!)?.assumingMemoryBound(to: UInt8.self), count: Int(dataSize)))
    }
    return header
}

class KeyableBorderlessWindow: NSWindow {
    override var canBecomeKey: Bool { return true }
    override var canBecomeMain: Bool { return true }
}

class PassthroughOverlayView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { return nil }
}

class HudBracketOverlayView: PassthroughOverlayView {
    var bracketColor: NSColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 0.92) {
        didSet { needsDisplay = true }
    }
    var secondaryAlpha: CGFloat = 0.28 {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        guard b.width > 40, b.height > 40 else { return }

        // İnce saydam dijital dış çerçeve
        let insetRect = b.insetBy(dx: 1.0, dy: 1.0)
        let borderPath = NSBezierPath(roundedRect: insetRect, xRadius: 15.0, yRadius: 15.0)
        bracketColor.withAlphaComponent(secondaryAlpha).setStroke()
        borderPath.lineWidth = 1.0
        borderPath.stroke()

        // Köşe Hologram Parantezleri (L-Brackets)
        let arm: CGFloat = 20.0
        let m: CGFloat = 5.0
        let bp = NSBezierPath()
        bp.lineWidth = 2.4
        bp.lineCapStyle = .round
        bp.lineJoinStyle = .round

        // Sol Üst
        bp.move(to: NSPoint(x: m, y: b.height - m - arm))
        bp.line(to: NSPoint(x: m, y: b.height - m))
        bp.line(to: NSPoint(x: m + arm, y: b.height - m))
        // Sağ Üst
        bp.move(to: NSPoint(x: b.width - m - arm, y: b.height - m))
        bp.line(to: NSPoint(x: b.width - m, y: b.height - m))
        bp.line(to: NSPoint(x: b.width - m, y: b.height - m - arm))
        // Sol Alt
        bp.move(to: NSPoint(x: m, y: m + arm))
        bp.line(to: NSPoint(x: m, y: m))
        bp.line(to: NSPoint(x: m + arm, y: m))
        // Sağ Alt
        bp.move(to: NSPoint(x: b.width - m - arm, y: m))
        bp.line(to: NSPoint(x: b.width - m, y: m))
        bp.line(to: NSPoint(x: b.width - m, y: m + arm))

        bracketColor.setStroke()
        bp.stroke()

        // Alt Orta Mikro Telemetri Çizgisi
        let bar = NSBezierPath()
        bar.lineWidth = 2.0
        bar.lineCapStyle = .round
        bar.move(to: NSPoint(x: b.midX - 28, y: 3.5))
        bar.line(to: NSPoint(x: b.midX + 28, y: 3.5))
        bracketColor.withAlphaComponent(0.55).setStroke()
        bar.stroke()
    }
}

class GlassHudButton: NSButton {
    init(frame: NSRect, symbol: String, isDanger: Bool = false) {
        super.init(frame: frame)
        self.isBordered = false
        self.wantsLayer = true
        self.title = ""
        self.layer?.cornerRadius = frame.height / 2.0
        self.layer?.borderWidth = 1.0
        if isDanger {
            self.layer?.backgroundColor = NSColor(calibratedRed: 1.0, green: 0.28, blue: 0.42, alpha: 0.16).cgColor
            self.layer?.borderColor = NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.55, alpha: 0.55).cgColor
        } else {
            self.layer?.backgroundColor = NSColor(calibratedRed: 0.0, green: 0.88, blue: 1.0, alpha: 0.12).cgColor
            self.layer?.borderColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 0.45).cgColor
        }
        let color = isDanger ? NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.70, alpha: 0.96) : NSColor(calibratedRed: 0.75, green: 0.96, blue: 1.0, alpha: 0.96)
        self.attributedTitle = NSAttributedString(
            string: symbol,
            attributes: [
                .foregroundColor: color,
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
            ]
        )
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

class SpatialPageCard: NSView {
    let pageId: String
    var pageTitle: String
    var currentURL: String
    let blurView: NSVisualEffectView
    let tintView: NSView
    let titleBar: NSView
    let statusDot: NSView
    let dividerLine: NSView
    let titleLabel: NSTextField
    let webClipView: NSView
    let webView: WKWebView
    let hudOverlay: HudBracketOverlayView

    var onFocus: ((SpatialPageCard) -> Void)?
    var onClose: ((SpatialPageCard) -> Void)?
    var onResizeStep: ((SpatialPageCard, CGFloat) -> Void)?

    private var dragStartMouseInParent: NSPoint?
    private var dragStartOrigin: NSPoint?

    init(pageId: String, indexNumber: Int = 1, title: String, urlStr: String, frame: NSRect) {
        self.pageId = pageId
        self.pageTitle = title
        self.currentURL = urlStr

        let barH: CGFloat = 38

        self.blurView = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: frame.width, height: frame.height))
        self.blurView.material = .hudWindow
        self.blurView.blendingMode = .withinWindow
        self.blurView.state = .active
        self.blurView.autoresizingMask = [.width, .height]
        self.blurView.wantsLayer = true
        self.blurView.layer?.cornerRadius = 16.0
        self.blurView.layer?.masksToBounds = true

        self.tintView = NSView(frame: NSRect(x: 0, y: 0, width: frame.width, height: frame.height))
        self.tintView.wantsLayer = true
        self.tintView.layer?.backgroundColor = NSColor(calibratedRed: 0.012, green: 0.055, blue: 0.115, alpha: 0.56).cgColor
        self.tintView.autoresizingMask = [.width, .height]

        self.titleBar = NSView(frame: NSRect(x: 0, y: frame.height - barH, width: frame.width, height: barH))
        self.titleBar.wantsLayer = true
        self.titleBar.layer?.backgroundColor = NSColor(calibratedRed: 0.01, green: 0.09, blue: 0.19, alpha: 0.38).cgColor
        self.titleBar.autoresizingMask = [.width, .minYMargin]

        self.statusDot = NSView(frame: NSRect(x: 14, y: 15, width: 8, height: 8))
        self.statusDot.wantsLayer = true
        self.statusDot.layer?.backgroundColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 1.0).cgColor
        self.statusDot.layer?.cornerRadius = 4.0

        let prefix = String(format: "%02d", max(1, indexNumber))
        self.titleLabel = NSTextField(labelWithString: "\(prefix) // \(title)")
        self.titleLabel.frame = NSRect(x: 28, y: 10, width: max(80, frame.width - 126), height: 18)
        self.titleLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
        self.titleLabel.textColor = NSColor(calibratedRed: 0.78, green: 0.96, blue: 1.0, alpha: 1.0)
        self.titleLabel.lineBreakMode = .byTruncatingTail
        self.titleLabel.autoresizingMask = [.width]

        self.dividerLine = NSView(frame: NSRect(x: 12, y: frame.height - barH, width: frame.width - 24, height: 1))
        self.dividerLine.wantsLayer = true
        self.dividerLine.layer?.backgroundColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 0.35).cgColor
        self.dividerLine.autoresizingMask = [.width, .minYMargin]

        let clipRect = NSRect(x: 7, y: 8, width: frame.width - 14, height: frame.height - barH - 10)
        self.webClipView = NSView(frame: clipRect)
        self.webClipView.wantsLayer = true
        self.webClipView.layer?.cornerRadius = 10.0
        self.webClipView.layer?.masksToBounds = true
        self.webClipView.layer?.borderColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 0.22).cgColor
        self.webClipView.layer?.borderWidth = 1.0
        self.webClipView.autoresizingMask = [.width, .height]

        let cfg = WKWebViewConfiguration()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let scrollCssJS = """
        (function(){
          try {
            var s = document.createElement('style');
            s.textContent = '::-webkit-scrollbar{width:6px;height:6px;}::-webkit-scrollbar-track{background:rgba(3,12,26,0.3);}::-webkit-scrollbar-thumb{background:rgba(0,229,255,0.45);border-radius:4px;}';
            document.head && document.head.appendChild(s);
          } catch(e) {}
        })();
        """
        cfg.userContentController.addUserScript(WKUserScript(source: scrollCssJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        self.webView = WKWebView(frame: self.webClipView.bounds, configuration: cfg)
        self.webView.autoresizingMask = [.width, .height]
        self.webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

        self.hudOverlay = HudBracketOverlayView(frame: NSRect(x: 0, y: 0, width: frame.width, height: frame.height))
        self.hudOverlay.autoresizingMask = [.width, .height]

        super.init(frame: frame)

        self.wantsLayer = true
        self.layer?.cornerRadius = 16.0
        self.layer?.masksToBounds = false
        self.layer?.shadowColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 1.0).cgColor
        self.layer?.shadowOpacity = 0.35
        self.layer?.shadowRadius = 16.0
        self.layer?.shadowOffset = NSSize(width: 0, height: -2)

        self.titleBar.addSubview(self.statusDot)
        self.titleBar.addSubview(self.titleLabel)

        let btnMinus = GlassHudButton(frame: NSRect(x: frame.width - 92, y: 8, width: 24, height: 22), symbol: "−")
        btnMinus.autoresizingMask = [.minXMargin]
        btnMinus.target = self
        btnMinus.action = #selector(handleShrinkTapped)
        self.titleBar.addSubview(btnMinus)

        let btnPlus = GlassHudButton(frame: NSRect(x: frame.width - 63, y: 8, width: 24, height: 22), symbol: "+")
        btnPlus.autoresizingMask = [.minXMargin]
        btnPlus.target = self
        btnPlus.action = #selector(handleExpandTapped)
        self.titleBar.addSubview(btnPlus)

        let btnClose = GlassHudButton(frame: NSRect(x: frame.width - 34, y: 8, width: 24, height: 22), symbol: "×", isDanger: true)
        btnClose.autoresizingMask = [.minXMargin]
        btnClose.target = self
        btnClose.action = #selector(handleCloseTapped)
        self.titleBar.addSubview(btnClose)

        self.webClipView.addSubview(self.webView)
        self.addSubview(self.blurView)
        self.addSubview(self.tintView)
        self.addSubview(self.titleBar)
        self.addSubview(self.dividerLine)
        self.addSubview(self.webClipView)
        self.addSubview(self.hudOverlay)

        if let u = URL(string: urlStr) {
            self.webView.load(URLRequest(url: u))
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    @objc func handleShrinkTapped() {
        onFocus?(self)
        onResizeStep?(self, -120)
    }

    @objc func handleExpandTapped() {
        onFocus?(self)
        onResizeStep?(self, 120)
    }

    @objc func handleCloseTapped() {
        onClose?(self)
    }

    func setFocusStyle(focused: Bool, grabbed: Bool) {
        if grabbed {
            let gold = NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.4, alpha: 1.0)
            self.alphaValue = 0.86
            hudOverlay.bracketColor = gold
            hudOverlay.secondaryAlpha = 0.65
            statusDot.layer?.backgroundColor = gold.cgColor
            dividerLine.layer?.backgroundColor = gold.withAlphaComponent(0.65).cgColor
            titleLabel.textColor = gold
            layer?.shadowColor = gold.cgColor
            layer?.shadowOpacity = 0.55
        } else if focused {
            let cyan = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 1.0)
            self.alphaValue = 0.90
            hudOverlay.bracketColor = cyan
            hudOverlay.secondaryAlpha = 0.42
            statusDot.layer?.backgroundColor = cyan.cgColor
            dividerLine.layer?.backgroundColor = cyan.withAlphaComponent(0.45).cgColor
            titleLabel.textColor = NSColor(calibratedRed: 0.82, green: 0.98, blue: 1.0, alpha: 1.0)
            layer?.shadowColor = cyan.cgColor
            layer?.shadowOpacity = 0.42
        } else {
            let softCyan = NSColor(calibratedRed: 0.0, green: 0.85, blue: 1.0, alpha: 0.55)
            self.alphaValue = 0.74
            hudOverlay.bracketColor = softCyan
            hudOverlay.secondaryAlpha = 0.22
            statusDot.layer?.backgroundColor = softCyan.cgColor
            dividerLine.layer?.backgroundColor = softCyan.withAlphaComponent(0.22).cgColor
            titleLabel.textColor = NSColor(calibratedRed: 0.68, green: 0.88, blue: 0.96, alpha: 0.85)
            layer?.shadowColor = softCyan.cgColor
            layer?.shadowOpacity = 0.18
        }
    }

    func scrollBy(deltaY: CGFloat) {
        let step = Int(deltaY)
        let js = """
        try {
          window.scrollBy(0, \(step));
          if (document.scrollingElement) { document.scrollingElement.scrollTop += \(step); }
          var cx = Math.floor(window.innerWidth / 2), cy = Math.floor(window.innerHeight / 2);
          var el = document.elementFromPoint(cx, cy);
          while (el && el !== document.body) {
            var st = window.getComputedStyle(el);
            if ((st.overflowY === 'auto' || st.overflowY === 'scroll') && el.scrollHeight > el.clientHeight + 20) {
              el.scrollTop += \(step);
              break;
            }
            el = el.parentElement;
          }
        } catch(e) {}
        """
        DispatchQueue.main.async {
            self.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    override func mouseDown(with event: NSEvent) {
        onFocus?(self)
        if let parent = superview {
            dragStartMouseInParent = parent.convert(event.locationInWindow, from: nil)
            dragStartOrigin = frame.origin
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let parent = superview,
              let startMouse = dragStartMouseInParent,
              let startOrig = dragStartOrigin else { return }
        let cur = parent.convert(event.locationInWindow, from: nil)
        var newX = startOrig.x + (cur.x - startMouse.x)
        var newY = startOrig.y + (cur.y - startMouse.y)
        newX = max(8, min(parent.bounds.width - frame.width - 8, newX))
        newY = max(8, min(parent.bounds.height - frame.height - 8, newY))
        setFrameOrigin(NSPoint(x: newX, y: newY))
    }

    override func mouseUp(with event: NSEvent) {
        dragStartMouseInParent = nil
        dragStartOrigin = nil
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, WKUIDelegate, WKNavigationDelegate, SFSpeechRecognizerDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    var window: KeyableBorderlessWindow!
    var mainWebView: WKWebView!

    // DOĞRUDAN UMAY.APP İÇİNDE ÇALIŞAN GİZLİ AVFOUNDATION + APPLE VISION KAMERA (15 FPS EL TAKİBİ)
    let camSession = AVCaptureSession()
    var lastVisionPostTime: TimeInterval = 0
    var lastHandTrackTime: TimeInterval = 0
    var lastLoggedGesture: String = "NONE"

    // 5 SAYFALI UZAYSAL İÇ EKRAN & JARVIS EL İMLECİ
    var spatialPages: [SpatialPageCard] = []
    weak var focusedPage: SpatialPageCard?
    weak var grabbedPage: SpatialPageCard?
    var lastWorkspaceActionId: Int64 = 0
    var handCursorView: PassthroughOverlayView!
    var gesturePillContainer: PassthroughOverlayView!
    var gesturePillLabel: NSTextField!

    var smoothCursorX: CGFloat = 0
    var smoothCursorY: CGFloat = 0
    var hasCursorInit: Bool = false
    var lastHandSeenTime: TimeInterval = 0
    var isPinching: Bool = false
    var pinchStartStreak: Int = 0
    var pinchMissStreak: Int = 0
    var lastPinchX: CGFloat = 0
    var lastPinchY: CGFloat = 0
    var prevScrollY: CGFloat = 0
    var hasScrollRef: Bool = false
    var prevTwoHandDist: CGFloat = 0
    var hasTwoHandRef: Bool = false
    var palmSwipeStartX: CGFloat = 0
    var palmSwipeStartTime: TimeInterval = 0
    var lastSwipeTime: TimeInterval = 0
    var openPalmHoldStart: TimeInterval = 0
    var lastOpenPalmInterrupt: TimeInterval = 0
    var lastHoverFocusTime: TimeInterval = 0
    var fistHoldStart: TimeInterval = 0
    weak var fistTargetPage: SpatialPageCard?
    var lastFistCloseTime: TimeInterval = 0

    var pollTimer: Timer?
    var idleActivity: NSObjectProtocol?
    var lastWakeId: Int64 = 0
    var isFullScreenMode: Bool = true
    var isUmayCurrentlySpeaking: Bool = false
    var speakingStartedTime: TimeInterval = 0
    var speakingEndedTime: TimeInterval = 0
    var isSpeechAuthorizedFlag: Bool = false
    var openPalmStopStreak: Int = 0
    var speechSessionGen: Int = 0

    let audioEngine = AVAudioEngine()
    let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "tr-TR"))
    var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    var recognitionTask: SFSpeechRecognitionTask?
    var lastTranscriptText: String = ""
    var silenceDebounceTimer: Timer?
    var lastSentCommandTime: TimeInterval = 0
    var lastInterruptTime: TimeInterval = 0

    // VAD WAV Kayıt Tamponu
    var isRecordingSpeech: Bool = false
    var speechSamples: [Float] = []
    var silenceFramesCount: Int = 0
    var activeSpeechFrames: Int = 0
    var currentSampleRate: Int = 48000

    // Alkış & Kurt Uluması
    var baselineRMS: Float = 0.012
    var lastClapTime: TimeInterval = 0
    var clapCount: Int = 0
    var howlFrames: Int = 0
    var lastAcousticWakeTime: TimeInterval = Date().timeIntervalSince1970

    func applicationDidFinishLaunching(_ notification: Notification) {
        let screen = NSScreen.main ?? NSScreen.screens.first!
        let fullFrame = screen.frame

        window = KeyableBorderlessWindow(
            contentRect: fullFrame,
            styleMask: [.borderless, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "UMAY"
        window.backgroundColor = NSColor(calibratedRed: 0.012, green: 0.027, blue: 0.063, alpha: 1.0)
        window.isOpaque = true
        window.hasShadow = true
        window.level = .normal
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false

        let mainConfig = WKWebViewConfiguration()
        mainConfig.mediaTypesRequiringUserActionForPlayback = []
        mainWebView = WKWebView(frame: window.contentView!.bounds, configuration: mainConfig)
        mainWebView.autoresizingMask = [.width, .height]
        mainWebView.uiDelegate = self
        mainWebView.navigationDelegate = self
        mainWebView.setValue(false, forKey: "drawsBackground")

        window.contentView?.wantsLayer = true
        window.contentView?.layer?.backgroundColor = NSColor(calibratedRed: 0.012, green: 0.027, blue: 0.063, alpha: 1.0).cgColor
        window.contentView?.addSubview(mainWebView)

        setupEmbeddedSubScreen()
        loadUmayInterface()
        bringToFront()
        startNativeTurkishVoiceAndAcousticEngine()
        startInProcessHiddenVisionCamera()

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.toggleWindowSize()
                return nil
            }
            return event
        }

        // Bekleme / ekran kapalı modunda bile mikrofonun uyanık kalması için idle system sleep engeli
        idleActivity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled], reason: "Umay Wolf Howl Acoustic Wake")

        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
            self?.syncWithUmayServer()
        }
    }

    func setupEmbeddedSubScreen() {
        setupSpatialOverlays()
    }

    func setupSpatialOverlays() {
        guard let root = window.contentView else { return }

        handCursorView = PassthroughOverlayView(frame: NSRect(x: 100, y: 100, width: 34, height: 34))
        handCursorView.wantsLayer = true
        handCursorView.layer?.backgroundColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 0.14).cgColor
        handCursorView.layer?.borderColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 0.95).cgColor
        handCursorView.layer?.borderWidth = 2.0
        handCursorView.layer?.cornerRadius = 17.0
        handCursorView.layer?.shadowColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 1.0).cgColor
        handCursorView.layer?.shadowOpacity = 0.85
        handCursorView.layer?.shadowRadius = 8.0
        let coreDot = PassthroughOverlayView(frame: NSRect(x: 13, y: 13, width: 8, height: 8))
        coreDot.wantsLayer = true
        coreDot.layer?.backgroundColor = NSColor(calibratedRed: 1.0, green: 0.85, blue: 0.45, alpha: 0.95).cgColor
        coreDot.layer?.cornerRadius = 4.0
        handCursorView.addSubview(coreDot)
        handCursorView.isHidden = true
        root.addSubview(handCursorView)

        let pillW: CGFloat = 330
        let pillH: CGFloat = 32
        gesturePillContainer = PassthroughOverlayView(frame: NSRect(x: (root.bounds.width - pillW) / 2, y: root.bounds.height - 46, width: pillW, height: pillH))
        gesturePillContainer.wantsLayer = true
        gesturePillContainer.layer?.borderColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 0.65).cgColor
        gesturePillContainer.layer?.borderWidth = 1.2
        gesturePillContainer.layer?.cornerRadius = 16.0
        gesturePillContainer.layer?.masksToBounds = true
        gesturePillContainer.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        gesturePillContainer.isHidden = true

        let pillBlur = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: pillW, height: pillH))
        pillBlur.material = .hudWindow
        pillBlur.blendingMode = .withinWindow
        pillBlur.state = .active
        gesturePillContainer.addSubview(pillBlur)

        let pillTint = NSView(frame: NSRect(x: 0, y: 0, width: pillW, height: pillH))
        pillTint.wantsLayer = true
        pillTint.layer?.backgroundColor = NSColor(calibratedRed: 0.01, green: 0.07, blue: 0.16, alpha: 0.58).cgColor
        gesturePillContainer.addSubview(pillTint)

        gesturePillLabel = NSTextField(labelWithString: "EL TAKİBİ AKTİF")
        gesturePillLabel.frame = NSRect(x: 10, y: 7, width: pillW - 20, height: 18)
        gesturePillLabel.alignment = .center
        gesturePillLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
        gesturePillLabel.textColor = NSColor(calibratedRed: 0.82, green: 0.97, blue: 1.0, alpha: 1.0)
        gesturePillContainer.addSubview(gesturePillLabel)
        root.addSubview(gesturePillContainer)
    }

    func raiseOverlaysToFront() {
        guard let root = window.contentView else { return }
        if handCursorView != nil {
            handCursorView.removeFromSuperview()
            root.addSubview(handCursorView)
        }
        if gesturePillContainer != nil {
            gesturePillContainer.removeFromSuperview()
            root.addSubview(gesturePillContainer)
        }
    }

    func focusCard(_ card: SpatialPageCard, grabbed: Bool = false) {
        guard let root = window.contentView else { return }
        focusedPage = card
        if grabbed { grabbedPage = card }
        card.removeFromSuperview()
        root.addSubview(card)
        for p in spatialPages {
            let isF = (p === card)
            let isG = (grabbedPage === p)
            p.setFocusStyle(focused: isF, grabbed: isG)
        }
        raiseOverlaysToFront()
    }

    func resizeCard(_ card: SpatialPageCard, deltaW: CGFloat, deltaH: CGFloat) {
        guard let root = window.contentView else { return }
        let bounds = root.bounds
        let oldF = card.frame
        let newW = max(320, min(bounds.width - 24, oldF.width + deltaW))
        let newH = max(220, min(bounds.height - 56, oldF.height + deltaH))
        let cx = oldF.midX
        let cy = oldF.midY
        var newX = cx - newW / 2
        var newY = cy - newH / 2
        newX = max(10, min(bounds.width - newW - 10, newX))
        newY = max(10, min(bounds.height - newH - 42, newY))
        card.setFrameOrigin(NSPoint(x: newX, y: newY))
        card.setFrameSize(NSSize(width: newW, height: newH))
    }

    func moveCard(_ card: SpatialPageCard, dx: CGFloat, dy: CGFloat) {
        guard let root = window.contentView else { return }
        let bounds = root.bounds
        var nx = card.frame.origin.x + dx
        var ny = card.frame.origin.y + dy
        nx = max(8, min(bounds.width - card.frame.width - 8, nx))
        ny = max(2, min(bounds.height - card.frame.height - 38, ny))
        card.setFrameOrigin(NSPoint(x: nx, y: ny))
    }

    func tileAllPages() {
        guard let root = window.contentView else { return }
        let count = spatialPages.count
        guard count > 0 else { return }
        let W = root.bounds.width
        let H = root.bounds.height - 46
        let pad: CGFloat = 16

        if count == 1 {
            let cw = min(920, W - 80)
            let ch = min(620, H - 60)
            spatialPages[0].frame = NSRect(x: (W - cw) / 2, y: (H - ch) / 2 + 10, width: cw, height: ch)
        } else if count == 2 {
            let cw = (W - pad * 3) / 2
            let ch = min(620, H - pad * 2)
            for (idx, p) in spatialPages.enumerated() {
                p.frame = NSRect(x: pad + CGFloat(idx) * (cw + pad), y: (H - ch) / 2 + 10, width: cw, height: ch)
            }
        } else if count <= 4 {
            let cw = (W - pad * 3) / 2
            let ch = (H - pad * 3) / 2
            for (idx, p) in spatialPages.enumerated() {
                let col = idx % 2
                let row = idx / 2
                let yPos = (row == 0) ? (pad * 2 + ch) : pad
                p.frame = NSRect(x: pad + CGFloat(col) * (cw + pad), y: yPos, width: cw, height: ch)
            }
        } else {
            // 5 Sayfa Dengeli Grid: Üstte 3 sayfa, Altta 2 geniş sayfa
            let ch = (H - pad * 3) / 2
            let topW = (W - pad * 4) / 3
            let botW = (W - pad * 3) / 2
            for (idx, p) in spatialPages.enumerated() {
                if idx < 3 {
                    p.frame = NSRect(x: pad + CGFloat(idx) * (topW + pad), y: pad * 2 + ch, width: topW, height: ch)
                } else {
                    let bIdx = idx - 3
                    p.frame = NSRect(x: pad + CGFloat(bIdx) * (botW + pad), y: pad, width: botW, height: ch)
                }
            }
        }
        raiseOverlaysToFront()
    }

    func defaultCardFrame(index: Int) -> NSRect {
        guard let root = window.contentView else { return NSRect(x: 40, y: 40, width: 520, height: 380) }
        let W = root.bounds.width
        let H = root.bounds.height
        let cw: CGFloat = min(560, W * 0.44)
        let ch: CGFloat = min(400, H * 0.46)
        let offset = CGFloat(index % 5) * 44.0
        let x = max(24, min(W - cw - 24, 38 + offset * 2.1))
        let y = max(24, min(H - ch - 52, H - ch - 56 - offset))
        return NSRect(x: x, y: y, width: cw, height: ch)
    }

    func notifyServerPageClosed(pageId: String) {
        guard let url = URL(string: "http://127.0.0.1:8999/api/workspace/close") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["id": pageId])
        URLSession.shared.dataTask(with: req).resume()
    }

    func closeCard(_ card: SpatialPageCard, notifyServer: Bool = true) {
        card.webView.loadHTMLString("<html><body style='background:#030710;'></body></html>", baseURL: nil)
        card.removeFromSuperview()
        spatialPages.removeAll { $0 === card }
        if grabbedPage === card { grabbedPage = nil }
        if focusedPage === card {
            focusedPage = spatialPages.last
            if let f = focusedPage { focusCard(f) }
        }
        if notifyServer {
            notifyServerPageClosed(pageId: card.pageId)
        }
    }

    func syncWorkspacePages(_ serverPages: [[String: Any]]) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let root = self.window.contentView else { return }
            let wantedIds = Set(serverPages.compactMap { $0["id"] as? String })

            let toRemove = self.spatialPages.filter { !wantedIds.contains($0.pageId) }
            for r in toRemove {
                self.closeCard(r, notifyServer: false)
            }

            for (idx, sp) in serverPages.enumerated() {
                guard let pid = sp["id"] as? String,
                      let title = sp["title"] as? String,
                      let urlStr = sp["url"] as? String else { continue }
                if self.spatialPages.first(where: { $0.pageId == pid }) == nil {
                    let card = SpatialPageCard(pageId: pid, indexNumber: idx + 1, title: title, urlStr: urlStr, frame: self.defaultCardFrame(index: idx))
                    card.onFocus = { [weak self] c in self?.focusCard(c) }
                    card.onClose = { [weak self] c in self?.closeCard(c, notifyServer: true) }
                    card.onResizeStep = { [weak self] c, step in self?.resizeCard(c, deltaW: step, deltaH: step * 0.72) }
                    root.addSubview(card)
                    self.spatialPages.append(card)
                    self.focusCard(card)
                }
            }
            if self.spatialPages.count == 1 && serverPages.count == 1 {
                self.tileAllPages()
            }
            self.raiseOverlaysToFront()
        }
    }

    func applyWorkspaceAction(_ action: String, payload: [String: Any]) {
        DispatchQueue.main.async {
            switch action {
            case "tile_all":
                self.tileAllPages()
            case "zoom_in":
                if let target = self.focusedPage ?? self.spatialPages.last {
                    self.focusCard(target)
                    self.resizeCard(target, deltaW: 140, deltaH: 98)
                }
            case "zoom_out":
                if let target = self.focusedPage ?? self.spatialPages.last {
                    self.focusCard(target)
                    self.resizeCard(target, deltaW: -140, deltaH: -98)
                }
            case "scroll_down":
                (self.focusedPage ?? self.spatialPages.last)?.scrollBy(deltaY: 360)
            case "scroll_up":
                (self.focusedPage ?? self.spatialPages.last)?.scrollBy(deltaY: -360)
            case "next_page":
                if self.spatialPages.count > 1, let cur = self.focusedPage,
                   let idx = self.spatialPages.firstIndex(where: { $0 === cur }) {
                    let next = self.spatialPages[(idx + 1) % self.spatialPages.count]
                    self.focusCard(next)
                } else if let first = self.spatialPages.first {
                    self.focusCard(first)
                }
            case "focus_page":
                if let fid = payload["id"] as? String ?? payload["focus_id"] as? String,
                   let card = self.spatialPages.first(where: { $0.pageId == fid }) {
                    self.focusCard(card)
                }
            case "close_active":
                if let pid = payload["id"] as? String,
                   let card = self.spatialPages.first(where: { $0.pageId == pid }) {
                    self.closeCard(card, notifyServer: false)
                } else if let target = self.focusedPage ?? self.spatialPages.last {
                    self.closeCard(target, notifyServer: false)
                }
            case "close_all":
                for p in self.spatialPages {
                    p.webView.loadHTMLString("<html><body style='background:#030710;'></body></html>", baseURL: nil)
                    p.removeFromSuperview()
                }
                self.spatialPages.removeAll()
                self.focusedPage = nil
                self.grabbedPage = nil
            default:
                break
            }
        }
    }

    func openInEmbeddedSubScreen(urlStr: String, title: String) {
        syncWorkspacePages([["id": "legacy_stage", "title": title, "url": urlStr]])
    }

    func closeEmbeddedSubScreen() {
        applyWorkspaceAction("close_all", payload: [:])
    }

    // -------------------------------------------------------------------------
    // ANINDA SÖZ KESME (BARGE-IN) FONKSİYONU
    // -------------------------------------------------------------------------
    func interruptUmaySpeechImmediately() {
        let now = Date().timeIntervalSince1970
        if now - lastInterruptTime < 0.8 { return }
        lastInterruptTime = now
        isUmayCurrentlySpeaking = false

        guard let url = URL(string: "http://127.0.0.1:8999/api/interrupt") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        URLSession.shared.dataTask(with: req).resume()
    }

    func startNativeTurkishVoiceAndAcousticEngine() {
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            DispatchQueue.main.async {
                self?.beginAudioTap(speechAuthorized: authStatus == .authorized)
            }
        }
    }

    func beginAudioTap(speechAuthorized: Bool) {
        self.isSpeechAuthorizedFlag = speechAuthorized
        if let line = ("[\(Date())] AUDIO_INIT speechAuthorized=\(speechAuthorized)\n").data(using: .utf8) {
            let vp = "/tmp/umay_hud_voice.log"
            if FileManager.default.fileExists(atPath: vp), let fh = FileHandle(forWritingAtPath: vp) {
                fh.seekToEndOfFile(); fh.write(line); fh.closeFile()
            } else {
                try? line.write(to: URL(fileURLWithPath: vp))
            }
        }
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        let sampleRate = Float(recordingFormat.sampleRate)
        currentSampleRate = Int(sampleRate)

        if speechAuthorized {
            startSpeechRecognitionSession()
        }

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: recordingFormat) { [weak self] (buffer, _) in
            guard let self = self else { return }
            let nowTap = Date().timeIntervalSince1970
            // Umay konuşurken veya sustuktan hemen sonraki 0.45 sn yankı penceresinde kendi sesini STT'ye besleme!
            if !self.isUmayCurrentlySpeaking && (nowTap - self.speakingEndedTime > 0.45) {
                self.recognitionRequest?.append(buffer)
            }
            self.processAcousticAndVADBuffer(buffer: buffer, sampleRate: sampleRate)
        }

        audioEngine.prepare()
        try? audioEngine.start()
    }

    func startSpeechRecognitionSession() {
        speechSessionGen += 1
        let mySessionGen = speechSessionGen
        recognitionTask?.cancel()
        recognitionTask = nil

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let recognitionRequest = recognitionRequest else { return }
        recognitionRequest.shouldReportPartialResults = true
        recognitionRequest.requiresOnDeviceRecognition = false
        if #available(macOS 13.0, *) {
            recognitionRequest.addsPunctuation = true
        }
        recognitionRequest.contextualStrings = ["Umay", "Antigravity", "Tailscale", "Tuncay", "Hyperliquid"]

        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            guard let self = self, self.speechSessionGen == mySessionGen else { return }

            if let result = result {
                let spoken = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                let low = spoken.lowercased()

                // Yalnızca konuşma başladıktan >1.8 sn sonra VE açık 2 kelimelik durdurma emri (hoparlör yankısını engellemek için) gelirse sustur!
                if self.isUmayCurrentlySpeaking {
                    let elapsed = Date().timeIntervalSince1970 - self.speakingStartedTime
                    if elapsed > 1.8 {
                        let explicitStopPhrases = ["umay dur", "umay sus", "umay kes", "umay yeter", "ümay dur", "ümay sus", "sustur", "yeter artık", "beni dinle"]
                        if explicitStopPhrases.contains(where: { low.contains($0) }) {
                            self.interruptUmaySpeechImmediately()
                            self.lastTranscriptText = ""
                            self.startSpeechRecognitionSession()
                            DispatchQueue.main.async {
                                self.mainWebView.evaluateJavaScript("document.getElementById('umay-voice-line').innerText = 'Seni dinliyorum...';", completionHandler: nil)
                            }
                            return
                        }
                    }
                    return
                }

                // Sesli kurt uluması ("auuu", "uuu") STT yakalaması -> Anında Bozkurt uyandırması!
                let nowW = Date().timeIntervalSince1970
                if (low.contains("auu") || low.contains("uuu") || low.contains("kurt ulu")) && (nowW - self.lastAcousticWakeTime > 12.0) {
                    self.lastAcousticWakeTime = nowW
                    self.lastTranscriptText = ""
                    DispatchQueue.main.async {
                        self.silenceDebounceTimer?.invalidate()
                        self.bringToFront()
                    }
                    self.sendAcousticWakeToServer(trigger: "WOLF_HOWL")
                    self.startSpeechRecognitionSession()
                    return
                }

                if !spoken.isEmpty && spoken != self.lastTranscriptText {
                    self.lastTranscriptText = spoken
                    DispatchQueue.main.async {
                        let safeJS = spoken.replacingOccurrences(of: "'", with: "\\'")
                        self.mainWebView.evaluateJavaScript("window.onNativeSpeechPartial && window.onNativeSpeechPartial('\(safeJS)');", completionHandler: nil)
                        self.silenceDebounceTimer?.invalidate()
                        self.silenceDebounceTimer = Timer.scheduledTimer(withTimeInterval: 1.45, repeats: false) { _ in
                            self.commitNativeVoiceCommand(spoken)
                        }
                    }
                }
            }
            if error != nil || (result?.isFinal ?? false) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    guard self.speechSessionGen == mySessionGen else { return }
                    self.lastTranscriptText = ""
                    self.startSpeechRecognitionSession()
                }
            }
        }
    }

    func commitNativeVoiceCommand(_ phrase: String) {
        if isUmayCurrentlySpeaking { return }
        let now = Date().timeIntervalSince1970
        if now - lastSentCommandTime < 1.3 { return }
        lastSentCommandTime = now
        speakingStartedTime = now

        isRecordingSpeech = false
        speechSamples.removeAll()

        let clean = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2 else { return }

        if let line = ("[\(Date())] VOICE: \(clean)\n").data(using: .utf8) {
            let vp = "/tmp/umay_hud_voice.log"
            if FileManager.default.fileExists(atPath: vp), let fh = FileHandle(forWritingAtPath: vp) {
                fh.seekToEndOfFile(); fh.write(line); fh.closeFile()
            } else {
                try? line.write(to: URL(fileURLWithPath: vp))
            }
        }

        if let url = URL(string: "http://127.0.0.1:8999/api/command") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["command": clean])
            URLSession.shared.dataTask(with: req).resume()
        }

        self.lastTranscriptText = ""
        self.startSpeechRecognitionSession()
    }

    func processAcousticAndVADBuffer(buffer: AVAudioPCMBuffer, sampleRate: Float) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameCount = Int(buffer.frameLength)
        if frameCount == 0 { return }

        var rms: Float = 0.0
        vDSP_rmsqv(channelData, 1, &rms, vDSP_Length(frameCount))
        var maxVal: Float = 0.0
        vDSP_maxmgv(channelData, 1, &maxVal, vDSP_Length(frameCount))

        var zc: Int = 0
        for i in 1..<frameCount {
            if (channelData[i] >= 0 && channelData[i - 1] < 0) || (channelData[i] < 0 && channelData[i - 1] >= 0) {
                zc += 1
            }
        }
        let estFreq = (Float(zc) * sampleRate) / (2.0 * Float(frameCount))

        DispatchQueue.main.async {
            self.mainWebView.evaluateJavaScript("window.onNativeAudioLevel && window.onNativeAudioLevel(\(rms), \(Int(estFreq)));", completionHandler: nil)
        }

        if rms < baselineRMS * 1.6 {
            baselineRMS = baselineRMS * 0.985 + rms * 0.015
            if baselineRMS < 0.005 { baselineRMS = 0.005 }
        }

        // UMAY konuşurken kendi hoparlör sesini kaydetme; ses seviyesinden kendi kendini ASLA susturma!
        if isUmayCurrentlySpeaking {
            isRecordingSpeech = false
            speechSamples.removeAll()
            return
        }

        let now = Date().timeIntervalSince1970
        let crest = maxVal / (rms + 1e-6)

        // MOTOR B: VAD -> WAV -> /api/stt_wav
        let voiceThreshold = max(0.018, baselineRMS * 2.4)
        if rms > voiceThreshold {
            if !isRecordingSpeech {
                isRecordingSpeech = true
                speechSamples.removeAll()
                activeSpeechFrames = 0
                silenceFramesCount = 0
                DispatchQueue.main.async {
                    if self.lastTranscriptText.isEmpty {
                        self.mainWebView.evaluateJavaScript("window.onNativeSpeechPartial && window.onNativeSpeechPartial('Seni dinliyorum...');", completionHandler: nil)
                    }
                }
            }
            activeSpeechFrames += 1
            silenceFramesCount = 0
            if speechSamples.count < currentSampleRate * 8 {
                let slice = UnsafeBufferPointer(start: channelData, count: frameCount)
                speechSamples.append(contentsOf: slice)
            }
        } else if isRecordingSpeech {
            silenceFramesCount += 1
            let slice = UnsafeBufferPointer(start: channelData, count: frameCount)
            speechSamples.append(contentsOf: slice)

            if silenceFramesCount >= 11 {
                let captured = speechSamples
                let speechLen = activeSpeechFrames
                isRecordingSpeech = false
                speechSamples.removeAll()
                activeSpeechFrames = 0
                silenceFramesCount = 0

                if !self.isSpeechAuthorizedFlag && speechLen >= 5 && self.lastTranscriptText.isEmpty && (now - self.lastSentCommandTime > 0.7) {
                    self.lastSentCommandTime = now
                    self.sendCapturedWavToServer(samples: captured, sampleRate: self.currentSampleRate)
                }
            }
        }

        if now - lastAcousticWakeTime < 12.0 { return }

        if maxVal > max(0.52, baselineRMS * 18.0) && crest > 4.0 {
            if now - lastClapTime > 0.16 && now - lastClapTime < 0.78 {
                clapCount += 1
            } else if now - lastClapTime >= 0.78 {
                clapCount = 1
            }
            lastClapTime = now
            if clapCount >= 2 {
                clapCount = 0
                lastAcousticWakeTime = now
                sendAcousticWakeToServer(trigger: "CLAP")
                return
            }
        }

        if estFreq >= 120.0 && estFreq <= 1800.0 && rms > max(0.025, baselineRMS * 2.8) && crest < 4.5 {
            howlFrames += 1
            if howlFrames >= 8 {
                howlFrames = 0
                lastAcousticWakeTime = now
                isRecordingSpeech = false
                speechSamples.removeAll()
                DispatchQueue.main.async {
                    self.silenceDebounceTimer?.invalidate()
                    self.lastTranscriptText = ""
                    self.bringToFront()
                }
                sendAcousticWakeToServer(trigger: "WOLF_HOWL")
            }
        } else {
            if howlFrames > 0 { howlFrames -= 1 }
        }
    }

    // -------------------------------------------------------------------------
    // DOĞRUDAN UMAY.APP İÇİNDE GİZLİ AVFOUNDATION + APPLE VISION (NESNE + KİŞİ + EL)
    // -------------------------------------------------------------------------
    func appendVisionLog(_ msg: String) {
        let line = "[\(Date())] \(msg)\n"
        let logPath = "/tmp/umay_hud_vision.log"
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: logPath),
               let fh = FileHandle(forWritingAtPath: logPath) {
                fh.seekToEndOfFile()
                fh.write(data)
                fh.closeFile()
            } else {
                try? data.write(to: URL(fileURLWithPath: logPath))
            }
        }
    }

    func startInProcessHiddenVisionCamera() {
        try? "Vision init...\n".write(toFile: "/tmp/umay_hud_vision.log", atomically: true, encoding: .utf8)
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self = self else { return }
            self.appendVisionLog("Camera access granted: \(granted)")
            guard granted else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                self.camSession.sessionPreset = .vga640x480
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device) else {
                    self.appendVisionLog("Failed to acquire AVCaptureDevice video input")
                    return
                }
                if self.camSession.canAddInput(input) { self.camSession.addInput(input) }
                let output = AVCaptureVideoDataOutput()
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: DispatchQueue(label: "com.umay.app.vision"))
                if self.camSession.canAddOutput(output) { self.camSession.addOutput(output) }
                self.camSession.startRunning()
                self.appendVisionLog("camSession started running: \(self.camSession.isRunning)")
            }
        }
    }

    func computeBrightnessLabel(_ pixelBuffer: CVPixelBuffer) -> String {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer) else { return "Normal Aydınlık" }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let ptr = baseAddr.assumingMemoryBound(to: UInt8.self)
        var totalLum: Double = 0
        var count: Int = 0
        for y in stride(from: 0, to: height, by: 16) {
            let row = ptr + y * bytesPerRow
            for x in stride(from: 0, to: width, by: 16) {
                let b = Double(row[x * 4])
                let g = Double(row[x * 4 + 1])
                let r = Double(row[x * 4 + 2])
                totalLum += (0.299 * r + 0.587 * g + 0.114 * b)
                count += 1
            }
        }
        guard count > 0 else { return "Normal Aydınlık" }
        let avg = totalLum / Double(count)
        if avg < 55.0 { return "Loş / Karanlık" }
        if avg > 185.0 { return "Çok Aydınlık" }
        return "Normal Aydınlık"
    }

    func handleMainThreadHandState(mode: String, normX: CGFloat, normY: CGFloat, twoHandDist: CGFloat, handsCount: Int) {
        let now = Date().timeIntervalSince1970
        guard let root = window.contentView else { return }

        if handsCount == 0 || mode == "NONE" {
            if now - lastHandSeenTime > 0.70 {
                handCursorView.isHidden = true
                gesturePillContainer.isHidden = true
                hasCursorInit = false
                hasScrollRef = false
                hasTwoHandRef = false
                openPalmHoldStart = 0
                if let g = grabbedPage {
                    grabbedPage = nil
                    focusCard(g, grabbed: false)
                }
                isPinching = false
                pinchStartStreak = 0
                pinchMissStreak = 0
            }
            return
        }

        lastHandSeenTime = now
        let bounds = root.bounds
        let rawX = (1.0 - normX) * bounds.width
        let rawY = normY * bounds.height

        if !hasCursorInit {
            smoothCursorX = rawX
            smoothCursorY = rawY
            hasCursorInit = true
        } else {
            let alpha: CGFloat = 0.42
            smoothCursorX = smoothCursorX + alpha * (rawX - smoothCursorX)
            smoothCursorY = smoothCursorY + alpha * (rawY - smoothCursorY)
        }

        handCursorView.isHidden = false
        handCursorView.setFrameOrigin(NSPoint(x: smoothCursorX - 14, y: smoothCursorY - 14))
        gesturePillContainer.isHidden = false
        raiseOverlaysToFront()

        if mode == "TWO_HAND_ZOOM" {
            fistHoldStart = 0
            if let g = grabbedPage { grabbedPage = nil; focusCard(g, grabbed: false) }
            isPinching = false
            hasScrollRef = false
            handCursorView.layer?.borderColor = NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.4, alpha: 1.0).cgColor
            gesturePillLabel.stringValue = "👐 İKİ EL: BÜYÜT / KÜÇÜLT"
            if let target = focusedPage ?? spatialPages.last {
                if hasTwoHandRef {
                    let deltaD = twoHandDist - prevTwoHandDist
                    if abs(deltaD) > 0.004 {
                        focusCard(target)
                        resizeCard(target, deltaW: deltaD * 1450.0, deltaH: deltaD * 980.0)
                    }
                }
                prevTwoHandDist = twoHandDist
                hasTwoHandRef = true
            }
            return
        }
        hasTwoHandRef = false

        if mode == "PINCH" {
            fistHoldStart = 0
            pinchStartStreak += 1
            pinchMissStreak = 0
            hasScrollRef = false

            if !isPinching && pinchStartStreak >= 2 {
                isPinching = true
                lastPinchX = smoothCursorX
                lastPinchY = smoothCursorY
                let hitPt = NSPoint(x: smoothCursorX, y: smoothCursorY)
                if let hit = spatialPages.reversed().first(where: { $0.frame.contains(hitPt) }) ?? focusedPage ?? spatialPages.last {
                    focusCard(hit, grabbed: true)
                }
            } else if isPinching {
                if let g = grabbedPage {
                    let dx = smoothCursorX - lastPinchX
                    let dy = smoothCursorY - lastPinchY
                    moveCard(g, dx: dx, dy: dy)
                    let inDismissZone = (g.frame.origin.y <= 18) || (smoothCursorY <= 58)
                    if inDismissZone {
                        let coral = NSColor(calibratedRed: 1.0, green: 0.28, blue: 0.42, alpha: 1.0)
                        handCursorView.layer?.borderColor = coral.cgColor
                        g.hudOverlay.bracketColor = coral
                        g.layer?.shadowColor = coral.cgColor
                        gesturePillLabel.stringValue = "⬇️ BIRAK: BU SAYFAYI KAPAT"
                    } else {
                        handCursorView.layer?.borderColor = NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.4, alpha: 1.0).cgColor
                        focusCard(g, grabbed: true)
                        gesturePillLabel.stringValue = "🤏 TUTMA: TAŞI (ALTA ÇEK = KAPAT)"
                    }
                }
                lastPinchX = smoothCursorX
                lastPinchY = smoothCursorY
            } else {
                handCursorView.layer?.borderColor = NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.4, alpha: 1.0).cgColor
                gesturePillLabel.stringValue = "🤏 TUTMA: SAYFAYI TAŞI"
            }
            return
        }

        if isPinching {
            pinchMissStreak += 1
            if pinchMissStreak >= 3 {
                isPinching = false
                pinchStartStreak = 0
                pinchMissStreak = 0
                if let g = grabbedPage {
                    grabbedPage = nil
                    let inDismissZone = (g.frame.origin.y <= 18) || (smoothCursorY <= 58)
                    if inDismissZone {
                        closeCard(g, notifyServer: true)
                        gesturePillLabel.stringValue = "✕ SAYFA KAPATILDI"
                    } else {
                        focusCard(g, grabbed: false)
                    }
                }
            }
        } else {
            pinchStartStreak = 0
        }

        handCursorView.layer?.borderColor = NSColor(calibratedRed: 0.0, green: 0.90, blue: 1.0, alpha: 0.95).cgColor

        if mode == "SCROLL" {
            fistHoldStart = 0
            gesturePillLabel.stringValue = "✌️ İKİ PARMAK: SAYFA KAYDIR"
            openPalmHoldStart = 0
            if let target = spatialPages.reversed().first(where: { $0.frame.contains(NSPoint(x: smoothCursorX, y: smoothCursorY)) }) ?? focusedPage ?? spatialPages.last {
                if focusedPage !== target { focusCard(target) }
                if hasScrollRef {
                    let dy = smoothCursorY - prevScrollY
                    if abs(dy) > 1.8 {
                        let jump = max(-160.0, min(160.0, -dy * 4.0))
                        target.scrollBy(deltaY: jump)
                    }
                }
                prevScrollY = smoothCursorY
                hasScrollRef = true
            }
            return
        }
        hasScrollRef = false

        if mode == "FIST" {
            openPalmHoldStart = 0
            let hitPt = NSPoint(x: smoothCursorX, y: smoothCursorY)
            if let target = spatialPages.reversed().first(where: { $0.frame.contains(hitPt) }) ?? focusedPage ?? spatialPages.last {
                if fistTargetPage !== target || fistHoldStart == 0 {
                    fistTargetPage = target
                    fistHoldStart = now
                }
                let coral = NSColor(calibratedRed: 1.0, green: 0.28, blue: 0.42, alpha: 1.0)
                handCursorView.layer?.borderColor = coral.cgColor
                target.hudOverlay.bracketColor = coral
                target.layer?.shadowColor = coral.cgColor
                gesturePillLabel.stringValue = "✊ YUMRUK: SAYFA KAPATILIYOR..."
                if (now - fistHoldStart >= 0.65) && (now - lastFistCloseTime > 1.2) {
                    lastFistCloseTime = now
                    fistHoldStart = 0
                    fistTargetPage = nil
                    closeCard(target, notifyServer: true)
                    gesturePillLabel.stringValue = "✕ SAYFA KAPATILDI"
                }
            } else {
                fistHoldStart = 0
                fistTargetPage = nil
                gesturePillLabel.stringValue = "✊ YUMRUK (AÇIK SAYFA YOK)"
            }
            return
        }
        fistHoldStart = 0
        fistTargetPage = nil

        if mode == "INDEX_POINT" {
            gesturePillLabel.stringValue = "👆 İŞARET: SAYFA SEÇ"
            openPalmHoldStart = 0
            let hitPt = NSPoint(x: smoothCursorX, y: smoothCursorY)
            if let hit = spatialPages.reversed().first(where: { $0.frame.contains(hitPt) }),
               hit !== focusedPage, (now - lastHoverFocusTime > 0.45) {
                lastHoverFocusTime = now
                focusCard(hit)
            }
            return
        }

        if mode == "OPEN_PALM" {
            if isUmayCurrentlySpeaking {
                openPalmStopStreak += 1
                gesturePillLabel.stringValue = "✋ STOP ALGILANDI"
                if openPalmStopStreak >= 2 && (now - lastOpenPalmInterrupt > 1.2) {
                    lastOpenPalmInterrupt = now
                    openPalmStopStreak = 0
                    interruptUmaySpeechImmediately()
                    gesturePillLabel.stringValue = "✋ DURDURULDU"
                }
            } else {
                openPalmStopStreak = 0
                gesturePillLabel.stringValue = "✋ AÇIK EL: SAYFA GEÇİŞ"
            }
            if palmSwipeStartTime == 0 || (now - palmSwipeStartTime > 0.55) {
                palmSwipeStartTime = now
                palmSwipeStartX = smoothCursorX
            } else if abs(smoothCursorX - palmSwipeStartX) > 135 && (now - lastSwipeTime > 0.95) {
                let goNext = (smoothCursorX - palmSwipeStartX) > 0
                lastSwipeTime = now
                palmSwipeStartTime = 0
                if spatialPages.count > 1, let cur = focusedPage,
                   let idx = spatialPages.firstIndex(where: { $0 === cur }) {
                    let nextIdx = goNext ? (idx + 1) % spatialPages.count : (idx - 1 + spatialPages.count) % spatialPages.count
                    focusCard(spatialPages[nextIdx])
                }
            }
            return
        }

        openPalmStopStreak = 0
        openPalmHoldStart = 0
        gesturePillLabel.stringValue = "🖐 EL ALGILANDI"
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date().timeIntervalSince1970
        let runHand = (now - lastHandTrackTime >= 0.065)
        let runScene = (now - lastVisionPostTime >= 1.5)
        if !runHand && !runScene { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        if runHand { lastHandTrackTime = now }

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        let handReq = VNDetectHumanHandPoseRequest()
        handReq.maximumHandCount = 2

        if !runScene {
            try? handler.perform([handReq])
        } else {
            lastVisionPostTime = now
            let faceReq = VNDetectFaceRectanglesRequest()
            let humanReq = VNDetectHumanRectanglesRequest()
            let classifyReq = VNClassifyImageRequest()
            try? handler.perform([handReq, faceReq, humanReq, classifyReq])

            let brightnessLabel = computeBrightnessLabel(pixelBuffer)
            let facesCount = faceReq.results?.count ?? 0
            let humansCount = humanReq.results?.count ?? 0
            let personTotal = max(facesCount, humansCount)
            let handCntScene = handReq.results?.count ?? 0

            let trLabels: [String: String] = [
                "glasses": "Gözlük", "eyeglasses": "Gözlük", "sunglasses": "Güneş Gözlüğü",
                "computer": "Bilgisayar", "laptop": "Dizüstü Bilgisayar", "desktop_computer": "Bilgisayar",
                "monitor": "Monitör", "display": "Ekran", "screen": "Ekran", "television": "Televizyon",
                "keyboard": "Klavye", "computer_keyboard": "Klavye", "mouse": "Bilgisayar Faresi",
                "telephone": "Telefon", "cellular_telephone": "Cep Telefonu", "smartphone": "Cep Telefonu", "mobile_phone": "Cep Telefonu",
                "mug": "Kupa Bardak", "cup": "Fincan", "coffee_cup": "Kahve Fincanı", "glass": "Cam Bardak", "teacup": "Çay Bardağı",
                "bottle": "Şişe", "water_bottle": "Su Şişesi", "drink": "İçecek",
                "book": "Kitap", "notebook": "Defter", "paper": "Kağıt", "pen": "Kalem", "pencil": "Kalem",
                "chair": "Sandalye", "armchair": "Koltuk", "couch": "Kanepe", "table": "Masa", "desk": "Çalışma Masası",
                "lamp": "Lamba", "plant": "Bitki", "cat": "Kedi", "dog": "Köpek", "watch": "Saat", "clock": "Saat",
                "headphones": "Kulaklık", "earphones": "Kulaklık", "microphone": "Mikrofon", "speaker": "Hoparlör",
                "bag": "Çanta", "backpack": "Sırt Çantası", "hat": "Şapka", "remote_control": "Kumanda",
                "pillow": "Yastık", "curtain": "Perde", "door": "Kapı", "window": "Pencere",
                "shirt": "Tişört / Gömlek", "jacket": "Ceket", "clothing": "Kıyafet",
                "necktie": "Kravat", "suit": "Takım Elbise", "tool": "Alet / Ekipman",
                "machine": "Cihaz", "consumer_electronics": "Elektronik Cihaz",
                "electronic_device": "Elektronik Cihaz", "furniture": "Mobilya"
            ]
            let ignoredGeneric: Set<String> = ["indoors", "indoor", "room", "adult", "person", "people", "portrait", "wall", "human", "man", "woman", "interior", "structure", "wood_processed", "material"]

            var detectedTr: [String] = []
            if let clsRes = classifyReq.results {
                for obs in clsRes where obs.confidence >= 0.12 {
                    let idLow = obs.identifier.lowercased()
                    if ignoredGeneric.contains(idLow) { continue }
                    if let tr = trLabels[idLow] {
                        if !detectedTr.contains(tr) { detectedTr.append(tr) }
                    } else {
                        var mapped = false
                        for (k, v) in trLabels {
                            if idLow.contains(k) {
                                if !detectedTr.contains(v) { detectedTr.append(v) }
                                mapped = true
                                break
                            }
                        }
                        if !mapped && obs.confidence >= 0.35 {
                            let cleanEng = obs.identifier.replacingOccurrences(of: "_", with: " ").capitalized
                            if !detectedTr.contains(cleanEng) { detectedTr.append(cleanEng) }
                        }
                    }
                    if detectedTr.count >= 8 { break }
                }
            }

            let payload: [String: Any] = [
                "faces_count": facesCount,
                "person_count": personTotal,
                "hands_count": handCntScene,
                "gesture": lastLoggedGesture,
                "brightness": brightnessLabel,
                "objects": detectedTr
            ]
            appendVisionLog("Frame analyzed: persons=\(personTotal), hands=\(handCntScene), gesture=\(lastLoggedGesture), objects=\(detectedTr)")
            if let url = URL(string: "http://127.0.0.1:8999/api/vision_native") {
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
                URLSession.shared.dataTask(with: req).resume()
            }
        }

        // Hızlı 15 FPS El Takibi ve Uzaysal Komut İşleme
        let handResults = handReq.results ?? []
        let hCount = handResults.count
        var mode = "NONE"
        var nX: CGFloat = 0.5
        var nY: CGFloat = 0.5
        var twoDist: CGFloat = 0.0

        func handCenter(_ h: VNHumanHandPoseObservation) -> CGPoint? {
            if let m = try? h.recognizedPoint(.middleMCP), m.confidence > 0.35 { return m.location }
            if let w = try? h.recognizedPoint(.wrist), w.confidence > 0.35 { return w.location }
            return nil
        }

        if hCount >= 2, let c1 = handCenter(handResults[0]), let c2 = handCenter(handResults[1]) {
            mode = "TWO_HAND_ZOOM"
            nX = (c1.x + c2.x) * 0.5
            nY = (c1.y + c2.y) * 0.5
            twoDist = hypot(c1.x - c2.x, c1.y - c2.y)
        } else if let h = handResults.first, let w = try? h.recognizedPoint(.wrist), w.confidence > 0.45 {
            func ext(_ tip: VNHumanHandPoseObservation.JointName, _ pip: VNHumanHandPoseObservation.JointName) -> Bool {
                guard let t = try? h.recognizedPoint(tip), let p = try? h.recognizedPoint(pip),
                      t.confidence > 0.45, p.confidence > 0.45 else { return false }
                return hypot(t.location.x - w.location.x, t.location.y - w.location.y) > hypot(p.location.x - w.location.x, p.location.y - w.location.y) * 1.12
            }
            let iUp = ext(.indexTip, .indexPIP)
            let mUp = ext(.middleTip, .middlePIP)
            let rUp = ext(.ringTip, .ringPIP)
            let lUp = ext(.littleTip, .littlePIP)
            let cnt = [iUp, mUp, rUp, lUp].filter { $0 }.count

            var pinchDetected = false
            var anchor = handCenter(h) ?? w.location
            if let tTip = try? h.recognizedPoint(.thumbTip), let iTip = try? h.recognizedPoint(.indexTip),
               tTip.confidence > 0.45, iTip.confidence > 0.45 {
                let pDist = hypot(tTip.location.x - iTip.location.x, tTip.location.y - iTip.location.y)
                if pDist < (isPinching ? 0.095 : 0.068) {
                    pinchDetected = true
                    anchor = CGPoint(x: (tTip.location.x + iTip.location.x) * 0.5, y: (tTip.location.y + iTip.location.y) * 0.5)
                }
            }

            if pinchDetected {
                mode = "PINCH"
            } else if iUp && mUp && !rUp && !lUp {
                mode = "SCROLL"
                if let iTip = try? h.recognizedPoint(.indexTip), iTip.confidence > 0.45 { anchor = iTip.location }
            } else if cnt >= 4 {
                mode = "OPEN_PALM"
            } else if iUp && !mUp && !rUp && !lUp {
                mode = "INDEX_POINT"
                if let iTip = try? h.recognizedPoint(.indexTip), iTip.confidence > 0.45 { anchor = iTip.location }
            } else if cnt == 0 {
                mode = "FIST"
            } else {
                mode = "HOVER"
            }
            nX = anchor.x
            nY = anchor.y
        }

        lastLoggedGesture = mode
        DispatchQueue.main.async { [weak self] in
            self?.handleMainThreadHandState(mode: mode, normX: nX, normY: nY, twoHandDist: twoDist, handsCount: hCount)
        }
    }

    func sendCapturedWavToServer(samples: [Float], sampleRate: Int) {
        let wavData = createWavData(from: samples, sampleRate: sampleRate)
        guard let url = URL(string: "http://127.0.0.1:8999/api/stt_wav") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        req.httpBody = wavData

        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let heard = json["heard"] as? String,
                  !heard.isEmpty else { return }

            DispatchQueue.main.async {
                let safeJS = heard.replacingOccurrences(of: "'", with: "\\'")
                self.mainWebView.evaluateJavaScript("document.getElementById('user-heard-line').innerText = '“\(safeJS)”';", completionHandler: nil)
            }
        }.resume()
    }

    func sendAcousticWakeToServer(trigger: String) {
        guard let url = URL(string: "http://127.0.0.1:8999/api/acoustic_wake") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["trigger": trigger])
        URLSession.shared.dataTask(with: req).resume()
    }

    func loadUmayInterface() {
        let baseURL = URL(string: "http://127.0.0.1:8999")!
        let homeDir = FileManager.default.homeDirectoryForCurrentUser
        let localPath = homeDir.appendingPathComponent("Desktop/Umay/public/index.html").path
        if let htmlString = try? String(contentsOfFile: localPath, encoding: .utf8) {
            mainWebView.loadHTMLString(htmlString, baseURL: baseURL)
        } else {
            mainWebView.load(URLRequest(url: baseURL))
        }
    }

    @available(macOS 12.0, *)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }

    func toggleWindowSize() {
        guard let screen = NSScreen.main else { return }
        if isFullScreenMode {
            isFullScreenMode = false
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            let w = screen.visibleFrame.width * 0.86
            let h = screen.visibleFrame.height * 0.86
            let x = screen.visibleFrame.origin.x + (screen.visibleFrame.width - w) / 2
            let y = screen.visibleFrame.origin.y + (screen.visibleFrame.height - h) / 2
            window.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true, animate: true)
        } else {
            isFullScreenMode = true
            window.styleMask = [.borderless, .resizable, .fullSizeContentView]
            window.setFrame(screen.frame, display: true, animate: true)
        }
    }

    func bringToFront() {
        DispatchQueue.main.async {
            if self.window.isMiniaturized {
                self.window.deminiaturize(nil)
            }
            self.window.makeKeyAndOrderFront(nil)
            self.window.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func syncWithUmayServer() {
        guard let url = URL(string: "http://127.0.0.1:8999/api/state") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

            let newSpeaking = (json["is_speaking"] as? Bool) ?? false
            if newSpeaking && !self.isUmayCurrentlySpeaking {
                self.speakingStartedTime = Date().timeIntervalSince1970
                DispatchQueue.main.async {
                    self.silenceDebounceTimer?.invalidate()
                    self.lastTranscriptText = ""
                    self.recognitionTask?.cancel()
                    self.recognitionTask = nil
                    self.recognitionRequest = nil
                }
            } else if !newSpeaking && self.isUmayCurrentlySpeaking {
                self.speakingEndedTime = Date().timeIntervalSince1970
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) {
                    guard !self.isUmayCurrentlySpeaking else { return }
                    self.lastTranscriptText = ""
                    self.startSpeechRecognitionSession()
                }
            }
            self.isUmayCurrentlySpeaking = newSpeaking

            if let wakeId = json["wake_id"] as? Int64, wakeId != 0 {
                if self.lastWakeId == 0 {
                    self.lastWakeId = wakeId
                } else if wakeId != self.lastWakeId {
                    self.lastWakeId = wakeId
                    self.bringToFront()
                }
            }

            if let wsPages = json["workspace_pages"] as? [[String: Any]] {
                if !wsPages.isEmpty {
                    self.syncWorkspacePages(wsPages)
                } else if let stage = json["active_stage"] as? [String: Any],
                          let visible = stage["visible"] as? Bool, visible,
                          let sType = stage["type"] as? String, sType == "webview",
                          let targetUrl = stage["url"] as? String, !targetUrl.isEmpty {
                    let title = (stage["title"] as? String) ?? "UMAY İÇ EKRAN"
                    self.openInEmbeddedSubScreen(urlStr: targetUrl, title: title)
                } else if !self.spatialPages.isEmpty {
                    self.closeEmbeddedSubScreen()
                }
            }

            if let wsAct = json["workspace_action"] as? [String: Any],
               let actId = wsAct["id"] as? Int64, actId > 0, actId != self.lastWorkspaceActionId,
               let actName = wsAct["action"] as? String {
                self.lastWorkspaceActionId = actId
                let payload = (wsAct["payload"] as? [String: Any]) ?? [:]
                self.applyWorkspaceAction(actName, payload: payload)
            }

            DispatchQueue.main.async {
                let nowT = Date().timeIntervalSince1970
                if self.hasCursorInit && (nowT - self.lastHandSeenTime > 0.85) {
                    self.handCursorView.isHidden = true
                    self.gesturePillContainer.isHidden = true
                    self.hasCursorInit = false
                    self.isPinching = false
                    if let g = self.grabbedPage {
                        self.grabbedPage = nil
                        self.focusCard(g, grabbed: false)
                    }
                }
            }
        }.resume()
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? FileManager.default.removeItem(atPath: lockFilePath)
    }
}

if !acquireSingletonLock() { exit(0) }
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
