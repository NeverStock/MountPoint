// SPDX-License-Identifier: GPL-2.0-or-later
#if BRIDGE_PANEL || BRIDGE_UI_TEST
import AppKit
import SwiftUI

// Keep window management, keyboard equivalents and the native toolbar in
// the disposable UI process. The main process continues to own the session.
final class BridgeWindow: NSWindow, NSToolbarDelegate {
    private let model: DashboardModel
    private let host: NSHostingController<Dashboard>
    private let reload = NSToolbarItem(itemIdentifier: .init("bridge.refresh"))
    private let languages = NSMenuToolbarItem(itemIdentifier: .init("bridge.language"))
    private let helpItem = NSToolbarItem(itemIdentifier: .init("bridge.help"))
    private var displayedLanguage: Language?
    private var translation: Language?
    init(model: DashboardModel) {
        self.model = model
        host = NSHostingController(rootView: Dashboard(model: model))
        super.init(contentRect:NSRect(x:0,y:0,width:Dashboard.width,height:450),
                   styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        title = "MountPoint"
        isReleasedWhenClosed = false
        isRestorable = false
        toolbarStyle = .unified
        let bar = NSToolbar(identifier: "local.mountpoint.toolbar")
        bar.displayMode = .iconOnly
        bar.allowsUserCustomization = false
        bar.autosavesConfiguration = false
        bar.delegate = self
        reload.target = self
        reload.action = #selector(refreshDrive)
        reload.autovalidates = false
        helpItem.target = self
        helpItem.action = #selector(instructions)
        languages.showsIndicator = true
        updateToolbar()
        toolbar = bar
        host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        contentViewController = host
        setContentSize(host.view.fittingSize)
    }

    func updateToolbar() {
        reload.isEnabled = !model.refreshing && !model.closing && (!model.busy || model.destination != nil)
        guard displayedLanguage != model.language || translation != Language.current else {return}
        displayedLanguage = model.language
        translation = Language.current
        for (item, key, icon) in [(reload,Phrase.refresh,"arrow.clockwise"),
                                  (languages,Phrase.language,"globe"),
                                  (helpItem,Phrase.how,"questionmark.circle")] {
            item.label = tr(key)
            item.toolTip = tr(key)
            item.image = NSImage(systemSymbolName:icon, accessibilityDescription:tr(key))
        }
        let menu = NSMenu(title:tr(.language))
        for language in Language.allCases {
            let option = NSMenuItem(title:language.name,action:#selector(selectLanguage(_:)),keyEquivalent:"")
            option.target = self
            option.representedObject = language.rawValue
            option.state = model.language == language ? .on : .off
            menu.addItem(option)
            if language == .system {menu.addItem(.separator())}
        }
        languages.menu = menu
    }
    func toolbarAllowedItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier] {
        [.flexibleSpace,reload.itemIdentifier,languages.itemIdentifier,helpItem.itemIdentifier]
    }
    func toolbarDefaultItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }
    func toolbar(_ toolbar:NSToolbar,itemForItemIdentifier id:NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag:Bool)->NSToolbarItem? {
        [reload,languages,helpItem].first { $0.itemIdentifier == id }
    }
    @objc private func selectLanguage(_ sender:NSMenuItem) {
        guard let code=sender.representedObject as? String, let choice=Language(rawValue:code) else {return}
        model.language=choice
    }
    @objc private func refreshDrive() { if reload.isEnabled { model.refreshButton() } }
    @objc private func instructions() { if attachedSheet == nil {model.help=true} }
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        let modifiers=event.modifierFlags.intersection([.command,.option,.control,.shift])
        if attachedSheet == nil {
            if modifiers == [.command] {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "w": performClose(nil); return true
                case "r": refreshDrive(); return true
                default: break
                }
            }
            if modifiers == [.command,.shift] && event.charactersIgnoringModifiers == "?" {
                instructions()
                return true
            }
        }
        return super.performKeyEquivalent(with:event)
    }
}
#endif
