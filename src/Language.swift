// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

enum Language: String, Codable, CaseIterable {
    case system, de, en, es, fr, it, pl, pt, tr, ru, uk, hy, hi
    case zhHans = "zh-Hans", zhHant = "zh-Hant", ja, ko
    static let preference = "BridgeInterfaceLanguage"
    static func load(_ prefs: UserDefaults = .standard) -> Language {
        Language(rawValue: prefs.string(forKey: preference) ?? "") ?? .system
    }
    func save(_ prefs: UserDefaults = .standard) {
        if self == .system { prefs.removeObject(forKey: Self.preference) }
        else { prefs.set(rawValue, forKey: Self.preference) }
    }
    static func preferred(_ ordered: [String]) -> Language {
        for identifier in ordered {
            let parts = identifier.lowercased().split { $0 == "-" || $0 == "_" }
            guard let base = parts.first else { continue }
            if base == "zh" {
                // An explicit script wins. Ignore BCP 47 extensions such as u-rg.
                let tags = parts.dropFirst().prefix { $0.count > 1 }
                if let script = tags.first(where: { $0 == "hans" || $0 == "hant" }) {
                    return script == "hant" ? .zhHant : .zhHans
                }
                return tags.contains { $0 == "tw" || $0 == "hk" || $0 == "mo" } ? .zhHant : .zhHans
            }
            if let lang = Language(rawValue: String(base)), lang != .system { return lang }
        }
        return .en
    }
    #if BRIDGE_PANEL
    static var windowSelection: Language = .system
    #endif
    static var current: Language {
        #if BRIDGE_PANEL
        let lang = windowSelection
        #else
        let lang = load()
        #endif
        return lang == .system ? preferred(Locale.preferredLanguages) : lang
    }
    var name: String {
        switch self {
        case .system: return Self.current.text(.system)
        case .de: return "Deutsch"
        case .en: return "English"
        case .es: return "Español"
        case .fr: return "Français"
        case .it: return "Italiano"
        case .pl: return "Polski"
        case .pt: return "Português"
        case .tr: return "Türkçe"
        case .ru: return "Русский"
        case .uk: return "Українська"
        case .hy: return "Հայերեն"
        case .hi: return "हिन्दी"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        }
    }
    // Look up one explicit language. AppKit can keep its system language
    // while an open window switches languages without restarting the engine.
    // Each immutable table is initialized once, only if its language is used.
    private static func loadTable(_ language:Language) -> [String:String] {
        guard let url=Bundle.main.resourceURL?.appendingPathComponent(language.rawValue+".lproj/Localizable.strings"),
              let data=try? Data(contentsOf:url),
              let table=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:String] else {return [:]}
        return table
    }
    private static let deStrings = loadTable(.de)
    private static let enStrings = loadTable(.en)
    private static let esStrings = loadTable(.es)
    private static let frStrings = loadTable(.fr)
    private static let itStrings = loadTable(.it)
    private static let plStrings = loadTable(.pl)
    private static let ptStrings = loadTable(.pt)
    private static let trStrings = loadTable(.tr)
    private static let ruStrings = loadTable(.ru)
    private static let ukStrings = loadTable(.uk)
    private static let hyStrings = loadTable(.hy)
    private static let hiStrings = loadTable(.hi)
    private static let zhHansStrings = loadTable(.zhHans)
    private static let zhHantStrings = loadTable(.zhHant)
    private static let jaStrings = loadTable(.ja)
    private static let koStrings = loadTable(.ko)
    private var table:[String:String] {
        switch self {
        case .system: return Self.current.table
        case .de: return Self.deStrings
        case .en: return Self.enStrings
        case .es: return Self.esStrings
        case .fr: return Self.frStrings
        case .it: return Self.itStrings
        case .pl: return Self.plStrings
        case .pt: return Self.ptStrings
        case .tr: return Self.trStrings
        case .ru: return Self.ruStrings
        case .uk: return Self.ukStrings
        case .hy: return Self.hyStrings
        case .hi: return Self.hiStrings
        case .zhHans: return Self.zhHansStrings
        case .zhHant: return Self.zhHantStrings
        case .ja: return Self.jaStrings
        case .ko: return Self.koStrings
        }
    }
    func text(_ key: Phrase, _ args: [String] = []) -> String {
        let format = table[key.rawValue] ?? Self.enStrings[key.rawValue] ?? key.rawValue
        return args.isEmpty ? format : String(format:format,arguments:args)
    }
}
func tr(_ key: Phrase, _ args: String...) -> String {
    Language.current.text(key,args)
}
func amount(_ number:Int64) -> String {
    let units: [(Int64,Phrase)] = [(1_000_000_000_000,.tb),(1_000_000_000,.gb),(1_000_000,.mb),(1_000,.kb),(1,.bytes)]
    let item = units.first(where:{number >= $0.0}) ?? (1,.bytes)
    let language = Language.current
    let numberText = (Double(number)/Double(item.0)).formatted(.number.locale(Locale(identifier:language.rawValue)).precision(.fractionLength(0...1)))
    return numberText + "\u{a0}" + language.text(item.1)
}

// Store message keys, not translated strings. Open errors follow the language picker.
struct Failure: LocalizedError {
    let key: Phrase
    private let arguments: [String]
    var suffix: Phrase?
    init(_ key: Phrase, _ args: String...) { self.key=key; arguments=args }
    static func from(_ error: Error) -> Failure {
        if let failure = error as? Failure {return failure}
        let native = error as NSError
        return Failure(.systemError, native.domain+" "+String(native.code))
    }
    var text: String {
        let language = Language.current
        return language.text(key,arguments) + (suffix.map { " " + language.text($0) } ?? "")
    }
    var errorDescription: String? { text }
}
// Keys in Localizable.strings
enum Phrase: String, Codable, CaseIterable {
    case journalHint, journalCheck, journalChecking, journalClean, journalUnsafe, journalReady, journalRepair
    case journalWarning, journalBackup, journalWorking, journalDone, journalFailed, journalRestore, journalOpen
    case slotUnavailable, unconfirmedFS, allDrives, unknownFS, encryptedDrive, protectedMedia, osUnmounted, formatDrive, formatWarning, confirmFormat, formatFailed, formatDone, formatting, volumeName, fileSystem, formatHint, confirmHint, activeDrive, readySystem
    case setupFolderName, setupCreateFolder, setupCreate, setupBootstrap, setupUpdate, setupUpdateNote, setupNext, setupExtension, setupTitle, setupSocket, setupService, setupApprove, setupManual, setupReady, setupNeedsInstall, setupRegister, setupTrouble, setupAccess, setupOffline, setupSkip, setupDisable, setupRemoval, setupDisabled, setupCheck
    case linuxHint, linuxDetail, linuxUnsupported, detached, unmounted
    case checkUpdates, autoUpdates, updateChecking, updateCurrent, updateAvailable, updateFailed
    case releasePage, updateNow, updateSource, updateNote, updateProgress, updateBuildError, updateReady, updateEject
    case directUpdate, updateDownload, updateVerify, updateTools, updateIntegrity, updateSpace, updateConnection
    case language, system, how, subtitle, drive, refresh
    case choose, check, enabled, connecting, waiting, manual
    case ejecting, safe, writable, readonly, ejectFinder, free
    case sidebarPath, sidebarHint, occupiedPath
    case settings, used, capacity, path, nopass, show, eject, openApp
    case startup, manualStart, manualHint, loginUnavailable
    case defaultMode, defaultHint, exceptions, thisVolume, inheritMode, login, quit, stillConnected, beforeQuit, back
    case saving, searching, noDrives, unavailable, insert, exceptionHint, emptyRules
    case noIdentity, recognized, background, confirmAll, confirmVolume, applyRule, writeWarning
    case approveLogin, loginItems, cancel
    case nextInsert, readAgain, wait, ejectHint, driveHint, idle
    case manualButton, manualTip, enable, enableTitle, connect
    case enableDetail, done, help1, help2, help3, helpNote
    case sd, image, disk, tb, gb, mb
    case kb, bytes, saveChoice, loginFailed, notApproved, delayed
    case revealFailed, stopFailed, commandFailed, noID, verify, unsupported
    case locked, already, ntfsCheck, wrongDevice, denied, mountFailed
    case fullAccess, serviceOffline, wrongCard, cardBusy, writeFailed, sessionFailed
    case listFailed, changed, noService, missingFuse, conflict, directory
    case eventFolder, eventAccess, busy, lost, orphan, interrupted, uncertain, finderFailed
    case restored, checkUtility, ejectUtility, systemError, preparing
}
