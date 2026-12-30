import Cocoa
import FlutterMacOS
import Combine
import SwiftUI
import ScreenCaptureKit
import AVFoundation

class MainFlutterWindow: NSWindow {
  private var notch: NotchController?
  private var windowChannel: FlutterMethodChannel?
  private var updateChannel: FlutterMethodChannel?
  private let systemAudio = SystemAudio()
  private var lastForeground: [String: Bool]?
  private var titlebarTimer: Timer?
  private var lastTitlebar: CGFloat = -1

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // "Living notch": now playing around the MacBook's camera notch.
    let channel = FlutterMethodChannel(
      name: "fm.segue/notch",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    notch = NotchController(channel: channel)

    // In-app update: hands the job to SegueUpdater (see macos/Updater).
    updateChannel = FlutterMethodChannel(
      name: "fm.segue/update",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    updateChannel?.setMethodCallHandler { call, result in
      guard call.method == "install", let a = call.arguments as? [String: String],
        let url = a["url"]
      else { return result(FlutterMethodNotImplemented) }
      let helper = Bundle.main.bundleURL
        .appendingPathComponent("Contents/Helpers/SegueUpdater.app")
      guard FileManager.default.fileExists(atPath: helper.path) else {
        return result("missing")
      }
      // Launch Services drops arguments from sandboxed apps: the job goes
      // to the helper as a URL instead.
      var c = URLComponents()
      c.scheme = "segue-updater"
      c.host = "install"
      c.queryItems = [
        URLQueryItem(name: "url", value: url),
        URLQueryItem(name: "app", value: Bundle.main.bundlePath),
        URLQueryItem(name: "pid", value: "\(ProcessInfo.processInfo.processIdentifier)"),
        URLQueryItem(name: "v", value: a["version"]),
        URLQueryItem(name: "t", value: a["title"]),
        URLQueryItem(name: "d", value: a["downloading"]),
        URLQueryItem(name: "i", value: a["installing"]),
        URLQueryItem(name: "f", value: a["failed"]),
      ]
      guard let job = c.url else { return result("bad url") }
      let cfg = NSWorkspace.OpenConfiguration()
      cfg.createsNewApplicationInstance = true
      NSWorkspace.shared.open([job], withApplicationAt: helper, configuration: cfg) { _, error in
        DispatchQueue.main.async { result(error == nil ? "ok" : "\(error!.localizedDescription)") }
      }
    }

    // "Что играет?" on this Mac: the sound every app plays, not the
    // microphone (see SystemAudio).
    let audioMethods = FlutterMethodChannel(
      name: "fm.segue/sysaudio",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    let audioEvents = FlutterEventChannel(
      name: "fm.segue/sysaudio/pcm",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    audioEvents.setStreamHandler(systemAudio)
    audioMethods.setMethodCallHandler { [weak self] call, result in
      guard let audio = self?.systemAudio else { return result(nil) }
      switch call.method {
      case "supported":
        if #available(macOS 13.0, *) { result(true) } else { result(false) }
      case "start":
        audio.start { error in DispatchQueue.main.async { result(error) } }
      case "stop":
        audio.stop()
        result(nil)
      case "openSettings":
        // Straight to the list in Privacy & Security.
        let pane = (call.arguments as? String) == "microphone"
          ? "Privacy_Microphone" : "Privacy_ScreenCapture"
        let url = URL(
          string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
        result(NSWorkspace.shared.open(url))
      case "relaunch":
        // macOS gives a running app screen & system audio only after a
        // restart: a fresh Segue starts, this one quits.
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) {
          _, error in
          DispatchQueue.main.async {
            result(error?.localizedDescription)
            if error == nil { NSApp.terminate(nil) }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // Whether the user can see the window: Flutter skips decoration
    // (and most redraws) while they work in another app.
    windowChannel = FlutterMethodChannel(
      name: "fm.segue/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    // Full screen (F in the app): the Mac's own, in a Space of its own.
    windowChannel?.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(false) }
      let full = self.styleMask.contains(.fullScreen)
      switch call.method {
      case "toggleFullScreen":
        self.toggleFullScreen(nil)
        result(!full)
      case "exitFullScreen":
        if full { self.toggleFullScreen(nil) }
        result(false)
      case "isFullScreen":
        result(full)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let nc = NotificationCenter.default
    for name in [
      NSApplication.didBecomeActiveNotification,
      NSApplication.didResignActiveNotification,
      NSApplication.didHideNotification,
      NSApplication.didUnhideNotification,
    ] {
      nc.addObserver(self, selector: #selector(reportForeground), name: name, object: nil)
    }
    for name in [
      NSWindow.didChangeOcclusionStateNotification,
      NSWindow.didMiniaturizeNotification,
      NSWindow.didDeminiaturizeNotification,
    ] {
      nc.addObserver(self, selector: #selector(reportForeground), name: name, object: self)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
      self?.reportForeground()
      if self?.styleMask.contains(.fullScreen) == true { self?.watchTitlebar(true) }
    }
    // Full screen: the menu bar and the title strip slide down over the
    // top of the window (on coming back to the app, or the cursor at the
    // top edge). Flutter is told how far, and moves its content down.
    nc.addObserver(
      forName: NSWindow.willEnterFullScreenNotification, object: self, queue: .main
    ) { [weak self] _ in self?.watchTitlebar(true) }
    nc.addObserver(
      forName: NSWindow.didExitFullScreenNotification, object: self, queue: .main
    ) { [weak self] _ in self?.watchTitlebar(false) }

    super.awakeFromNib()
  }

  private func watchTitlebar(_ on: Bool) {
    titlebarTimer?.invalidate()
    titlebarTimer = nil
    if on {
      let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
        self?.reportTitlebar()
      }
      RunLoop.main.add(t, forMode: .common)
      titlebarTimer = t
    } else {
      sendTitlebar(0)
    }
  }

  private func reportTitlebar() {
    // Hidden or in another Space: nothing covers anything worth moving.
    guard styleMask.contains(.fullScreen), NSApp.isActive,
      let strip = standardWindowButton(.closeButton)?.window, strip !== self,
      strip.alphaValue > 0,
      let bar = titlebarView()
    else { return sendTitlebar(0) }
    // The strip's own frame stays put (on a Mac with a camera notch it
    // sits over the window even when hidden); the bar inside it is what
    // slides, from above the window's top down onto it.
    let r = strip.convertToScreen(bar.convert(bar.bounds, to: nil))
    sendTitlebar(min(r.height, max(0, frame.maxY - r.minY)))
  }

  /// The view with the window's buttons and title that slides in full screen.
  private func titlebarView() -> NSView? {
    var v = standardWindowButton(.closeButton)?.superview
    while let x = v, String(describing: type(of: x)) != "NSTitlebarContainerView" {
      v = x.superview
    }
    return v ?? standardWindowButton(.closeButton)?.superview
  }

  private func sendTitlebar(_ h: CGFloat) {
    let v = h.rounded()
    if v == lastTitlebar { return }
    lastTitlebar = v
    windowChannel?.invokeMethod("titlebar", arguments: Double(v))
  }

  @objc private func reportForeground() {
    let visible = !isMiniaturized && occlusionState.contains(.visible)
      && !NSApp.isHidden
    let state = ["visible": visible, "active": NSApp.isActive]
    if state == lastForeground { return }
    lastForeground = state
    windowChannel?.invokeMethod("foreground", arguments: state)
  }
}

// MARK: - Model

/// What the notch shows; set from Flutter over the method channel.
final class NotchModel: ObservableObject {
  @Published var title = ""
  @Published var artist = ""
  @Published var artwork: NSImage?
  @Published var playing = false
  @Published var accent = Color(red: 1, green: 0.6, blue: 0.46)
  @Published var hasTrack = false
  @Published var expanded = false
  @Published var hovering = false
  @Published var enabled = true
  @Published var liked = false

  /// Set when the music plays on another device ("на iPhone").
  @Published var device = ""
  /// Texts in the app's language (sent by Flutter).
  @Published var onDevice = ""
  @Published var idleText = "Nothing is playing"
  @Published var openText = "Open Segue"

  /// 0…1, and whether the volume HUD shows (while scrolling).
  @Published var volume: Double = 1
  @Published var showVolume = false

  /// -1 / +1 while a two-finger swipe skips, for a nudge animation.
  @Published var swipe: CGFloat = 0

  var open: Bool { expanded || hovering }
  /// Paused for a while: the notch steps back until music plays again.
  @Published var resting = false

  var visible: Bool { enabled && hasTrack && !resting }

  /// Size of the black shape right now.
  var shapeSize: CGSize {
    if !visible { return CGSize(width: notchWidth, height: notchHeight) }
    if open {
      return CGSize(width: 440, height: notchHeight + 142)
    }
    // Collapsed: a little wider than the notch, cover left, bars right.
    return CGSize(width: notchWidth + 84, height: notchHeight)
  }

  /// Position at `positionAt`, moving on while playing.
  @Published var position: Double = 0
  @Published var duration: Double = 0
  @Published var positionAt = Date()

  var notchWidth: CGFloat = 190
  var notchHeight: CGFloat = 32

  func seconds(at now: Date) -> Double {
    let p = position + (playing ? now.timeIntervalSince(positionAt) : 0)
    return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
  }

  func progress(at now: Date) -> Double {
    guard duration > 0 else { return 0 }
    return seconds(at: now) / duration
  }

  /// Sends an action back to the app: toggle, next, prev, like, open,
  /// seek (seconds), volume (0…1).
  var command: (String, Double?) -> Void = { _, _ in }
}

// MARK: - Window

/// A borderless panel over the notch that never takes focus. Clicks on its
/// transparent parts fall through to the menu bar.
final class NotchPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

final class NotchController {
  private let model = NotchModel()
  private lazy var desktop = DesktopWidget(model: model)
  private let channel: FlutterMethodChannel
  private var panel: NotchPanel?
  private var lastTitle = ""
  private var peekWork: DispatchWorkItem?
  private var artworkURL = ""
  private var sizing: AnyCancellable?
  private var shrinkWork: DispatchWorkItem?

  /// Room for the expanded island; the visible shape is drawn inside it.
  static let canvas = CGSize(width: 520, height: 200)

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    model.command = { [weak self] op, value in
      if op == "open" {
        // Bring Segue forward; Flutter then opens the full player.
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0 is MainFlutterWindow }?.makeKeyAndOrderFront(nil)
      }
      var args: [String: Any] = ["op": op]
      if let v = value { args["value"] = v }
      self?.channel.invokeMethod("command", arguments: args)
    }
    channel.setMethodCallHandler { [weak self] call, result in
      // Whether this Mac has a notched screen: settings offer the notch
      // only there.
      if call.method == "hasNotch" { return result(Self.notchScreen() != nil) }
      self?.handle(call)
      result(nil)
    }
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification,
      object: nil, queue: .main
    ) { [weak self] _ in self?.place() }
    // The window is only as big as what's visible, so it never catches
    // clicks meant for the menu bar or the tabs below it. It grows before
    // the island opens and shrinks after it has closed.
    sizing = model.objectWillChange
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.fit() }
  }

  private var currentOpen = false

  private func fit() {
    guard panel != nil else { return }
    let open = model.open && model.visible
    if open == currentOpen { return }
    currentOpen = open
    shrinkWork?.cancel()
    if open {
      // Exactly the open island: leaving it closes it.
      place()
    } else {
      let work = DispatchWorkItem { [weak self] in self?.place() }
      shrinkWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }
  }

  /// The built-in display with a camera notch, if any.
  private static func notchScreen() -> NSScreen? {
    NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
  }

  private func makePanel() {
    guard panel == nil else { return }
    let p = NotchPanel(
      contentRect: NSRect(origin: .zero, size: Self.canvas),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.level = .statusBar + 1
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    p.isMovable = false
    p.hidesOnDeactivate = false
    let host = HoverHostingView(rootView: NotchView(model: model))
    host.onHover = { [weak self] inside in
      guard let self = self else { return }
      // A light tap on the trackpad as the island opens.
      if inside && !self.model.open && self.model.visible {
        NSHapticFeedbackManager.defaultPerformer.perform(
          .levelChange, performanceTime: .now)
      }
      withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
        self.model.hovering = inside
      }
    }
    host.onScroll = { [weak self] e in self?.scrolled(e) }
    host.frame = NSRect(origin: .zero, size: Self.canvas)
    p.contentView = host
    panel = p
    place()
  }

  /// Top centre of the notched screen, [size] or just the visible shape.
  private func place(size: CGSize? = nil) {
    guard let p = panel, let screen = Self.notchScreen() else {
      panel?.orderOut(nil)
      return
    }
    let left = screen.auxiliaryTopLeftArea?.width ?? 0
    let right = screen.auxiliaryTopRightArea?.width ?? 0
    model.notchWidth = max(150, screen.frame.width - left - right)
    model.notchHeight = screen.safeAreaInsets.top
    let s = size ?? model.shapeSize
    let f = screen.frame
    p.setFrame(
      NSRect(x: f.midX - s.width / 2, y: f.maxY - s.height,
             width: s.width, height: s.height),
      display: true)
    if model.visible { p.orderFrontRegardless() } else { p.orderOut(nil) }
  }

  private func handle(_ call: FlutterMethodCall) {
    guard let a = call.arguments as? [String: Any] else { return }
    switch call.method {
    case "enabled":
      model.enabled = a["value"] as? Bool ?? true
      if model.enabled { makePanel() } else { panel?.orderOut(nil) }
    case "desktopWidget":
      desktop.setShown(a["value"] as? Bool ?? false)
    case "alwaysOnTop":
      let on = a["value"] as? Bool ?? false
      for w in NSApp.windows where w is MainFlutterWindow {
        w.level = on ? .floating : .normal
      }
    case "update":
      // The notch only exists on notched screens; the desktop widget
      // shares this data everywhere.
      if Self.notchScreen() != nil && model.enabled { makePanel() }
      let title = a["title"] as? String ?? ""
      model.hasTrack = !title.isEmpty
      model.title = title
      model.artist = a["artist"] as? String ?? ""
      model.playing = a["playing"] as? Bool ?? false
      trackPause()
      model.position = (a["position"] as? Double) ?? 0
      model.duration = (a["duration"] as? Double) ?? 0
      model.positionAt = Date()
      if let c = a["accent"] as? Int {
        model.accent = Color(
          red: Double((c >> 16) & 0xff) / 255,
          green: Double((c >> 8) & 0xff) / 255,
          blue: Double(c & 0xff) / 255)
      }
      model.liked = a["liked"] as? Bool ?? false
      model.device = a["device"] as? String ?? ""
      model.onDevice = a["onDevice"] as? String ?? ""
      if let t = a["idleText"] as? String { model.idleText = t }
      if let t = a["openText"] as? String { model.openText = t }
      if !model.showVolume, let v = a["volume"] as? Double { model.volume = v }
      loadArtwork(a["artwork"] as? String ?? "")
      if !currentOpen && panel != nil { place() }
      lastTitle = title
    case "expand":
      // Keeps the island open (screenshots, tests).
      peekWork?.cancel()
      withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
        model.expanded = a["value"] as? Bool ?? false
      }
    default:
      break
    }
  }

  // Scroll up/down over the notch: volume. Two-finger swipe sideways:
  // next / previous track.
  private var swipeAccum: CGFloat = 0
  private var swipeDone = false
  private var volumeWork: DispatchWorkItem?
  private var restWork: DispatchWorkItem?

  /// Hides the notch after a pause of a few seconds; shows it on play.
  private func trackPause() {
    restWork?.cancel()
    if model.playing {
      if model.resting {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
          model.resting = false
        }
      }
      return
    }
    let work = DispatchWorkItem { [weak self] in
      guard let self = self, !self.model.playing, !self.model.hovering else { return }
      withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
        self.model.resting = true
      }
      // Let the shape shrink into the notch, then take the window away.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
        if self?.model.resting == true { self?.place() }
      }
    }
    restWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
  }

  private func scrolled(_ e: NSEvent) {
    let dx = e.scrollingDeltaX, dy = e.scrollingDeltaY
    if e.phase == .began { swipeAccum = 0; swipeDone = false }
    if abs(dx) > abs(dy) {
      guard e.hasPreciseScrollingDeltas, !swipeDone else { return }
      swipeAccum += dx
      if abs(swipeAccum) > 70 {
        swipeDone = true
        let next = swipeAccum < 0
        model.command(next ? "next" : "prev", nil)
        withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) {
          model.swipe = next ? -1 : 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
          withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
            self?.model.swipe = 0
          }
        }
      }
      return
    }
    let step = e.hasPreciseScrollingDeltas ? dy / 400 : dy / 25
    let v = min(max(model.volume + Double(step), 0), 1)
    model.volume = v
    model.showVolume = true
    model.command("volume", v)
    volumeWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      withAnimation(.easeOut(duration: 0.3)) { self?.model.showVolume = false }
    }
    volumeWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
  }

  private func peek() {
    peekWork?.cancel()
    model.expanded = true
    let work = DispatchWorkItem { [weak self] in self?.model.expanded = false }
    peekWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.8, execute: work)
  }

  private func loadArtwork(_ url: String) {
    guard url != artworkURL else { return }
    artworkURL = url
    if url.isEmpty {
      model.artwork = nil
      return
    }
    if url.hasPrefix("/") || url.hasPrefix("file:") {
      let path = url.hasPrefix("file:") ? (URL(string: url)?.path ?? url) : url
      model.artwork = NSImage(contentsOfFile: path)
      return
    }
    guard let u = URL(string: url) else { return }
    URLSession.shared.dataTask(with: u) { [weak self] data, _, _ in
      guard let data = data, let image = NSImage(data: data) else { return }
      DispatchQueue.main.async {
        if self?.artworkURL == url { self?.model.artwork = image }
      }
    }.resume()
  }
}

/// Hosting view that sees the mouse even while Segue isn't the active app
/// (SwiftUI's onHover doesn't), and takes the first click on its buttons.
final class HoverHostingView<Content: View>: NSHostingView<Content> {
  var onHover: (Bool) -> Void = { _ in }
  var onScroll: (NSEvent) -> Void = { _ in }
  private var area: NSTrackingArea?

  override func scrollWheel(with event: NSEvent) { onScroll(event) }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let a = area { removeTrackingArea(a) }
    let a = NSTrackingArea(
      rect: .zero,
      options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self, userInfo: nil)
    addTrackingArea(a)
    area = a
  }

  override func mouseEntered(with event: NSEvent) { onHover(true) }
  override func mouseExited(with event: NSEvent) { onHover(false) }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Views

/// Notch-coloured shape: flat top that melts into the screen edge, round
/// bottom corners, and small inward curves where it meets the menu bar.
struct NotchShape: Shape {
  var bottomRadius: CGFloat
  var topRadius: CGFloat = 6

  var animatableData: CGFloat {
    get { bottomRadius }
    set { bottomRadius = newValue }
  }

  func path(in r: CGRect) -> Path {
    var p = Path()
    let t = topRadius, b = min(bottomRadius, r.height / 2)
    p.move(to: CGPoint(x: r.minX, y: r.minY))
    p.addQuadCurve(
      to: CGPoint(x: r.minX + t, y: r.minY + t),
      control: CGPoint(x: r.minX + t, y: r.minY))
    p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
    p.addQuadCurve(
      to: CGPoint(x: r.minX + t + b, y: r.maxY),
      control: CGPoint(x: r.minX + t, y: r.maxY))
    p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
    p.addQuadCurve(
      to: CGPoint(x: r.maxX - t, y: r.maxY - b),
      control: CGPoint(x: r.maxX - t, y: r.maxY))
    p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
    p.addQuadCurve(
      to: CGPoint(x: r.maxX, y: r.minY),
      control: CGPoint(x: r.maxX - t, y: r.minY))
    p.closeSubpath()
    return p
  }
}

struct NotchView: View {
  @ObservedObject var model: NotchModel

  private var open: Bool { model.open }
  private var visible: Bool { model.visible }
  private var size: CGSize { model.shapeSize }

  var body: some View {
    VStack(spacing: 0) {
      ZStack(alignment: .top) {
        NotchShape(bottomRadius: open ? 26 : 10)
          .fill(Color.black)
          .shadow(color: .black.opacity(open ? 0.45 : 0), radius: 18, y: 6)
        if visible {
          if open { expanded.transition(.opacity) } else { collapsed.transition(.opacity) }
        }
      }
      .frame(width: size.width, height: size.height)
      .contentShape(NotchShape(bottomRadius: 10))
      .animation(.spring(response: 0.42, dampingFraction: 0.78), value: size)
      .animation(.easeInOut(duration: 0.2), value: open)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  private var cover: some View {
    Group {
      if let img = model.artwork {
        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
      } else {
        LinearGradient(
          colors: [model.accent, model.accent.opacity(0.4)],
          startPoint: .topLeading, endPoint: .bottomTrailing)
      }
    }
  }

  private var collapsed: some View {
    HStack {
      cover
        .frame(width: 22, height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .offset(x: model.swipe * 6)
      Spacer()
      if model.showVolume {
        // Volume while scrolling over the notch.
        HStack(spacing: 5) {
          Image(systemName: model.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(.white)
          ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.2))
            Capsule().fill(model.accent).frame(width: 30 * model.volume)
          }
          .frame(width: 30, height: 4)
        }
        .transition(.opacity)
      } else {
        Bars(playing: model.playing, color: model.accent)
          .frame(width: 20, height: 14)
          .transition(.opacity)
      }
    }
    .padding(.horizontal, 14)
    .frame(height: model.notchHeight)
  }

  private var expanded: some View {
    VStack(spacing: 0) {
      Spacer().frame(height: model.notchHeight + 6)
      HStack(spacing: 14) {
        Button(action: { model.command("open", nil) }) {
          cover
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .shadow(color: model.accent.opacity(0.45), radius: 10)
        }
        .buttonStyle(.plain)
        .help(model.openText)
        .offset(x: model.swipe * 14)
        VStack(alignment: .leading, spacing: 3) {
          Text(model.title)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.white)
            .lineLimit(1)
          HStack(spacing: 5) {
            Text(model.artist)
              .font(.system(size: 12, weight: .medium))
              .foregroundColor(.white.opacity(0.6))
              .lineLimit(1)
            if !model.device.isEmpty {
              // Playing on another of your devices.
              HStack(spacing: 3) {
                Image(systemName: "iphone").font(.system(size: 9, weight: .bold))
                Text(model.onDevice).font(.system(size: 10, weight: .bold))
              }
              .foregroundColor(model.accent)
              .padding(.horizontal, 6).padding(.vertical, 2)
              .background(Capsule().fill(model.accent.opacity(0.18)))
            }
          }
        }
        Spacer(minLength: 0)
        Button(action: { model.command("like", nil) }) {
          Image(systemName: model.liked ? "heart.fill" : "heart")
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(model.liked ? Color(red: 1, green: 0.42, blue: 0.5) : .white.opacity(0.75))
            .frame(width: 34, height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      Seeker(model: model).padding(.top, 10)
      HStack(spacing: 18) {
        button("backward.fill", "prev", size: 16)
        button(model.playing ? "pause.fill" : "play.fill", "toggle", size: 24)
        button("forward.fill", "next", size: 16)
      }
      .padding(.top, 4)
    }
    .padding(.horizontal, 22)
    .padding(.bottom, 10)
  }

  private func button(_ symbol: String, _ op: String, size: CGFloat) -> some View {
    Button(action: { model.command(op, nil) }) {
      Image(systemName: symbol)
        .font(.system(size: size, weight: .bold))
        .foregroundColor(.white)
        .frame(width: 38, height: 34)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

/// Progress you can click or drag to seek, with the times on both sides.
struct Seeker: View {
  @ObservedObject var model: NotchModel
  @State private var drag: Double?

  private func time(_ s: Double) -> String {
    let t = Int(s.rounded())
    return String(format: "%d:%02d", t / 60, t % 60)
  }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
      let f = drag ?? model.progress(at: ctx.date)
      HStack(spacing: 8) {
        Text(time(drag.map { $0 * model.duration } ?? model.seconds(at: ctx.date)))
          .frame(width: 34, alignment: .trailing)
        GeometryReader { g in
          ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.15))
            Capsule().fill(model.accent).frame(width: g.size.width * f)
          }
          .frame(height: drag == nil ? 4 : 6)
          .frame(maxHeight: .infinity)
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0)
              .onChanged { v in drag = min(max(v.location.x / g.size.width, 0), 1) }
              .onEnded { v in
                let x = min(max(v.location.x / g.size.width, 0), 1)
                model.command("seek", x * model.duration)
                model.position = x * model.duration
                model.positionAt = Date()
                drag = nil
              })
        }
        .frame(height: 14)
        Text(time(model.duration)).frame(width: 34, alignment: .leading)
      }
      .font(.system(size: 10, weight: .medium).monospacedDigit())
      .foregroundColor(.white.opacity(0.55))
    }
  }
}

/// Little dancing bars in the cover's colour (calm and low when paused).
///
/// They move by Core Animation, in the window server: drawn by SwiftUI on
/// a timeline, they re-laid out and redrew the notch on the main thread
/// many times a second, all the time music played, even with Segue's
/// window hidden.
struct Bars: NSViewRepresentable {
  var playing: Bool
  var color: Color

  func makeNSView(context: Context) -> BarsView { BarsView() }

  func updateNSView(_ view: BarsView, context: Context) {
    view.update(playing: playing, color: NSColor(color).cgColor)
  }
}

final class BarsView: NSView {
  private static let width: CGFloat = 3, gap: CGFloat = 2.5, height: CGFloat = 14
  private var bars: [CALayer] = []
  private var playing: Bool?

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    for _ in 0..<4 {
      let bar = CALayer()
      bar.cornerRadius = Self.width / 2
      bar.anchorPoint = CGPoint(x: 0.5, y: 0)  // grows up from the bottom
      layer?.addSublayer(bar)
      bars.append(bar)
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  override var intrinsicContentSize: NSSize {
    NSSize(width: 4 * Self.width + 3 * Self.gap, height: Self.height)
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let total = 4 * Self.width + 3 * Self.gap
    var x = (bounds.width - total) / 2
    let bottom = (bounds.height - Self.height) / 2
    for bar in bars {
      bar.bounds = CGRect(x: 0, y: 0, width: Self.width, height: Self.height)
      bar.position = CGPoint(x: x + Self.width / 2, y: bottom)
      x += Self.width + Self.gap
    }
    CATransaction.commit()
  }

  func update(playing: Bool, color: CGColor) {
    for bar in bars { bar.backgroundColor = color }
    guard playing != self.playing else { return }
    self.playing = playing
    for (i, bar) in bars.enumerated() {
      bar.removeAllAnimations()
      guard playing else {
        bar.transform = CATransform3DMakeScale(1, 0.18, 1)
        continue
      }
      // The same motion as before: 0.3 + 0.7 |sin(ωt + φ)|, one period of
      // it on a loop.
      let w = 3.2 + Double(i) * 0.9, phase = Double(i) * 1.7
      let period = Double.pi / w
      let steps = 24
      let values: [Double] = (0...steps).map { k in
        let t = period * Double(k) / Double(steps)
        return max(2.5 / 14, 0.3 + 0.7 * abs(sin(w * t + phase)))
      }
      let a = CAKeyframeAnimation(keyPath: "transform.scale.y")
      a.values = values
      a.duration = period
      a.repeatCount = .infinity
      a.calculationMode = .linear
      bar.transform = CATransform3DIdentity
      bar.add(a, forKey: "dance")
    }
  }
}

// MARK: - Desktop widget

/// A now-playing card that lives on the desktop, under windows, like a
/// widget (real macOS widgets need a paid Apple signing identity). Drag it
/// anywhere; the place is remembered.
final class DesktopWidget {
  private let model: NotchModel
  private var panel: NotchPanel?

  init(model: NotchModel) { self.model = model }

  func setShown(_ on: Bool) {
    if !on {
      panel?.orderOut(nil)
      return
    }
    if panel == nil { make() }
    panel?.orderFrontRegardless()
  }

  private func make() {
    let size = NSSize(width: 340, height: 118)
    let p = NotchPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = true
    // Just above the desktop icons, below every window.
    p.level = NSWindow.Level(
      rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    p.isMovableByWindowBackground = true
    p.hidesOnDeactivate = false
    let host = HoverHostingView(rootView: DesktopCard(model: model))
    host.frame = NSRect(origin: .zero, size: size)
    p.contentView = host
    if !p.setFrameUsingName("SegueDesktopWidget"), let screen = NSScreen.main {
      let v = screen.visibleFrame
      p.setFrameOrigin(NSPoint(x: v.maxX - size.width - 24, y: v.maxY - size.height - 24))
    }
    p.setFrameAutosaveName("SegueDesktopWidget")
    panel = p
  }
}

struct DesktopCard: View {
  @ObservedObject var model: NotchModel

  var body: some View {
    ZStack {
      // Solid base: the blur thins out at the edges.
      Color(red: 0.09, green: 0.08, blue: 0.11)
      // The cover, blurred and darkened, as the card's background.
      Group {
        if let img = model.artwork {
          Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            .blur(radius: 28, opaque: true)
        } else {
          LinearGradient(
            colors: [model.accent.opacity(0.7), Color(red: 0.12, green: 0.1, blue: 0.16)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        }
      }
      Color.black.opacity(0.45)
      HStack(spacing: 14) {
        Group {
          if let img = model.artwork {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
          } else {
            ZStack {
              Color.white.opacity(0.08)
              Image(systemName: "music.note").font(.system(size: 26)).foregroundColor(.white.opacity(0.6))
            }
          }
        }
        .frame(width: 86, height: 86)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        .onTapGesture { model.command("open", nil) }
        VStack(alignment: .leading, spacing: 2) {
          Text(model.hasTrack ? model.title : "Segue")
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.white).lineLimit(1)
          Text(model.hasTrack ? model.artist : model.idleText)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.white.opacity(0.65)).lineLimit(1)
          TimelineView(.periodic(from: .now, by: 1)) { ctx in
            GeometryReader { g in
              ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule().fill(model.accent).frame(width: g.size.width * model.progress(at: ctx.date))
              }
            }
            .frame(height: 3)
          }
          .padding(.top, 6)
          HStack(spacing: 6) {
            control("backward.fill", "prev", 13)
            Button(action: { model.command("toggle", nil) }) {
              Image(systemName: model.playing ? "pause.fill" : "play.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.black)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.white))
            }
            .buttonStyle(.plain)
            control("forward.fill", "next", 13)
            Spacer()
            Bars(playing: model.playing, color: model.accent).frame(width: 18, height: 12)
          }
          .padding(.top, 6)
        }
      }
      .padding(16)
    }
    .frame(width: 340, height: 118)
    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 26, style: .continuous)
        .stroke(Color.white.opacity(0.1), lineWidth: 1))
  }

  private func control(_ symbol: String, _ op: String, _ size: CGFloat) -> some View {
    Button(action: { model.command(op, nil) }) {
      Image(systemName: symbol)
        .font(.system(size: size, weight: .bold))
        .foregroundColor(.white)
        .frame(width: 30, height: 30)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}


// MARK: - System audio

/// The sound this Mac plays (all apps but Segue), for recognising a song:
/// ScreenCaptureKit with audio only — no picture is kept. Sent to Dart as
/// 16 kHz mono 16-bit PCM, like the microphone. macOS asks once for
/// "Screen & System Audio Recording".
final class SystemAudio: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private var stream: AnyObject?  // SCStream (macOS 13+)
  private var output: AnyObject?
  private let queue = DispatchQueue(label: "fm.segue.sysaudio")

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  /// Calls [done] with nil once sound is coming, or with why it isn't.
  func start(done: @escaping (String?) -> Void) {
    guard #available(macOS 13.0, *) else { return done("unsupported") }
    stop()
    SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, error in
      guard let content = content, let display = content.displays.first else {
        // No permission: macOS shows its own prompt and returns an error.
        return done("permission")
      }
      let mine = content.applications.filter {
        $0.bundleIdentifier == Bundle.main.bundleIdentifier
      }
      let filter = SCContentFilter(
        display: display, excludingApplications: mine, exceptingWindows: [])
      let config = SCStreamConfiguration()
      config.capturesAudio = true
      config.excludesCurrentProcessAudio = true
      config.sampleRate = 16000
      config.channelCount = 1
      // The picture isn't used: as small and rare as allowed.
      config.width = 2
      config.height = 2
      config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
      config.queueDepth = 3
      let out = SystemAudioOutput { [weak self] data in
        guard let self = self else { return }
        DispatchQueue.main.async { self.sink?(FlutterStandardTypedData(bytes: data)) }
      }
      let stream = SCStream(filter: filter, configuration: config, delegate: nil)
      do {
        try stream.addStreamOutput(out, type: .audio, sampleHandlerQueue: self.queue)
      } catch {
        return done("\(error.localizedDescription)")
      }
      stream.startCapture { error in
        if let error = error {
          done("\(error.localizedDescription)")
        } else {
          self.stream = stream
          self.output = out
          done(nil)
        }
      }
    }
  }

  func stop() {
    if #available(macOS 13.0, *), let s = stream as? SCStream {
      s.stopCapture { _ in }
    }
    stream = nil
    output = nil
  }
}

@available(macOS 13.0, *)
private final class SystemAudioOutput: NSObject, SCStreamOutput {
  init(onPcm: @escaping (Data) -> Void) {
    self.onPcm = onPcm
  }

  private let onPcm: (Data) -> Void

  func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .audio, sample.isValid else { return }
    var list = AudioBufferList()
    var block: CMBlockBuffer?
    let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
      sample,
      bufferListSizeNeededOut: nil,
      bufferListOut: &list,
      bufferListSize: MemoryLayout<AudioBufferList>.size,
      blockBufferAllocator: nil,
      blockBufferMemoryAllocator: nil,
      flags: 0,
      blockBufferOut: &block)
    guard status == noErr, let raw = list.mBuffers.mData else { return }
    // ScreenCaptureKit gives 32-bit float samples; Shazam's fingerprint
    // wants 16-bit integers.
    let count = Int(list.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
    let floats = raw.bindMemory(to: Float.self, capacity: count)
    var ints = [Int16](repeating: 0, count: count)
    for i in 0..<count {
      ints[i] = Int16(max(-1, min(1, floats[i])) * 32767)
    }
    onPcm(ints.withUnsafeBufferPointer { Data(buffer: $0) })
  }
}
