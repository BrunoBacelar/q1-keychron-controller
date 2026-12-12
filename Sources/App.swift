import SwiftUI
import AppKit
import Combine
import UserNotifications

final class GlassPanel: NSPanel {
    var onHide: (() -> Void)?
    override func orderOut(_ sender: Any?) { super.orderOut(sender); onHide?() }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) {orderOut(nil)}
}
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var item: NSStatusItem!
    private var panel: GlassPanel!
    private var batterySubscription: AnyCancellable?
    private var runtimeSubscription: AnyCancellable?
    private var lifecycle: WorkspaceLifecycle?
    private let model = LightingModel()
    private var isReview: Bool { CommandLine.arguments.contains("--visual-review") }
    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Q1 Keychron Controller")
            button.image?.isTemplate = true
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.toolTip = "Q1 Keychron Controller — luz e modo do teclado"
            button.setAccessibilityLabel("Q1 Keychron Controller — luz e modo do teclado")
            button.target = self; button.action = #selector(togglePanel)
        }
        batterySubscription = model.$battery.combineLatest(model.$connected, model.$telemetryDelayed)
            .map { reading, online, delayed -> MenuBatteryPresentation in
                let value = online ? reading.percent.map { "\($0)%" } ?? "—" : "—"
                return MenuBatteryPresentation(title: " " + value, tooltip: "Q1 Keychron Controller · Bateria: " + value + (delayed ? " · Última leitura; atualização pendente" : ""), accessibility: "Q1 Keychron Controller — bateria " + value)
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let button = self?.item.button else { return }
                if button.title != state.title { button.title = state.title }
                if button.toolTip != state.tooltip { button.toolTip = state.tooltip }
                button.setAccessibilityLabel(state.accessibility)
            }
        panel = GlassPanel(contentRect: NSRect(x:0,y:0,width:382,height:720),styleMask:[.borderless],backing:.buffered,defer:false)
        panel.onHide = { [weak self] in self?.model.panelVisible = false }
        panel.title = "Q1 Keychron Controller"
        panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        panel.setAccessibilityRole(.window); panel.setAccessibilitySubrole(.standardWindow)
        let host = NSHostingController(rootView: PanelView(model:model,onSizeChange:{ [weak self] size in self?.resize(size) }).fixedSize(horizontal:false,vertical:true))
        host.sizingOptions = [.preferredContentSize]
        host.view.wantsLayer = true; host.view.layer?.backgroundColor = NSColor.clear.cgColor
        let glass = NSGlassEffectView(frame:panel.contentView!.bounds)
        glass.style = .regular; glass.cornerRadius = 26
        glass.appearance = NSAppearance(named: .darkAqua)
        glass.tintColor = NSColor.black.withAlphaComponent(0.18)
        panel.appearance = NSAppearance(named: .darkAqua)
        glass.contentView = host.view
        let container = NSViewController()
        container.view = glass
        container.addChild(host)
        panel.contentViewController = container
        UNUserNotificationCenter.current().delegate = self
        lifecycle = WorkspaceLifecycle(onSleep: { [weak self] in self?.model.systemWillSleep() }, onWake: { [weak self] in self?.model.systemDidWake() })
        runtimeSubscription = model.objectWillChange.debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.writeRuntime() }
        model.startAutomations()
        if isReview || !UserDefaults.standard.bool(forKey:"hasLaunched") {
            UserDefaults.standard.set(true,forKey:"hasLaunched")
            DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { [weak self] in self?.showPanel() }
        }
    }
    private func writeRuntime() {
        var status = model.runtimeStatus()
        status["menuTitle"] = item.button?.title ?? ""
        status["panelVisible"] = panel.isVisible
        RuntimeRecorder.store(status)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
    func resize(_ size: CGSize) {
        guard let panel, size.width>=300,size.height>=300 else { return }
        let top=panel.frame.maxY
        panel.setContentSize(size)
        if panel.isVisible { panel.setFrameOrigin(NSPoint(x:panel.frame.minX,y:top-size.height)) }
    }
    @objc func togglePanel() { if panel.isVisible { panel.orderOut(nil) } else { showPanel() } }
    func showPanel() {
        guard let button=item.button else { return }
        model.checkBluetoothPermission()
        model.refresh(force:true)
        NSApp.activate(ignoringOtherApps:true)
        if isReview { panel.center() }
        else if let window=button.window {
            let anchor=window.convertToScreen(button.convert(button.bounds,to:nil))
            let screen=window.screen ?? NSScreen.main!
            let visible=screen.visibleFrame
            let x=min(max(anchor.midX-panel.frame.width/2,visible.minX+8),visible.maxX-panel.frame.width-8)
            panel.setFrameOrigin(NSPoint(x:x,y:max(visible.minY+8,anchor.minY-panel.frame.height-8)))
        }
        panel.makeKeyAndOrderFront(nil)
        if !model.panelVisible { model.panelVisible = true }
    }
    func applicationDidResignActive(_ notification:Notification) { if !isReview { panel?.orderOut(nil) } }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool { showPanel(); return false }
}
private struct MenuBatteryPresentation: Equatable { let title: String; let tooltip: String; let accessibility: String }

@main enum Q1GlassApp {
    @MainActor private static var delegate:AppDelegate?
    @MainActor static func main() {
        if CommandLine.arguments.contains("--hid-worker") {exit(HIDWorkerMain.run())}
        let application=NSApplication.shared
        application.setActivationPolicy(CommandLine.arguments.contains("--visual-review") ? .regular : .accessory)
        delegate=AppDelegate();application.delegate=delegate
        application.run()
    }
}
