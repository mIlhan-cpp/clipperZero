import AppKit
import Carbon
import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = Model()
    var status: NSStatusItem!
    var panel: NSWindow!
    var hotkey: EventHotKeyRef?
    var timer: Timer?
    var lastApp: NSRunningApplication?
    var localMonitor: Any?
    var observers: [NSObjectProtocol] = []
    func applicationDidFinishLaunching(_ note: Notification) {
        let other = NSRunningApplication.runningApplications(withBundleIdentifier: "local.clipshelf.mac").first { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if let other { other.activate(options: []); NSApp.terminate(nil); return }
        installMainMenu()
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 575, height: 470), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = "clipperZero"; panel.isReleasedWhenClosed = false; panel.delegate = self
        panel.contentView = NSHostingView(rootView: Panel(model: model))
        panel.center()
        model.show = { [weak self] in self?.present() }
        model.hide = { [weak self] in self?.dismiss() }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "clipperZero")
        let menu = NSMenu()
        menu.addItem(withTitle: "Open clipperZero   ⌃⌥V", action: #selector(present), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit clipperZero", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "").target = NSApp
        status.menu = menu
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, ptr in
            guard let ptr else { return noErr }
            Unmanaged<App>.fromOpaque(ptr).takeUnretainedValue().present()
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), nil)
        let code = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x43534846, id: 1), GetApplicationEventTarget(), 0, &hotkey)
        if code != noErr { model.message = "Control–Option–V is in use. Open clipperZero from the menu bar." }
        let clock = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.model.tick() }
        timer = clock; RunLoop.main.add(clock, forMode: .common)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown,.leftMouseDown,.scrollWheel]) { [weak self] event in
            self?.model.touch()
            if event.type == .keyDown, event.keyCode == 53, self?.model.draft == nil {
                self?.dismiss(); return nil
            }
            return event
        }
        let secure: (Notification) -> Void = { [weak self] _ in self?.model.lock(); self?.model.clearSecret(); self?.panel.orderOut(nil) }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main, using: secure))
        }
        observers.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main, using: secure))
        present()
    }
    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "clipperZero")
        appMenu.addItem(withTitle: "Quit clipperZero", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        // A nil target forwards each editing command to the focused control.
        for (title, action, key) in [
            ("Cut", "cut:", "x"),
            ("Copy", "copy:", "c"),
            ("Paste", "paste:", "v"),
            ("Select All", "selectAll:", "a")
        ] {
            editMenu.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
    }

    @objc func present() {
        if let active = NSWorkspace.shared.frontmostApplication, active.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastApp = active
            model.browser = active.bundleIdentifier
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
    func dismiss() {
        model.candidate = nil
        panel.orderOut(nil)
        lastApp?.activate(options: [])
    }
    func windowWillClose(_ notification: Notification) { model.candidate = nil }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { present(); return true }
    func applicationWillTerminate(_ notification: Notification) { model.clearSecret(); model.lock() }
}

let instance = App()
let application = NSApplication.shared
application.delegate = instance
application.setActivationPolicy(.accessory)
application.run()
