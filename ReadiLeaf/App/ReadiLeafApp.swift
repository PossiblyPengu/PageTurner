import CoreSpotlight
import SwiftUI
import UIKit
import UserNotifications

/// Where iOS hands the app a background session's events — Drive downloads that finished while it was not running.
@MainActor
final class ReadiLeafAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        switch identifier {
        case DriveDownloads.identifier:
            DriveDownloads.shared.holdBackgroundCompletion(completionHandler)
        case NeuralDownloader.identifier:
            NeuralVoiceStore.shared.holdBackgroundCompletion(completionHandler)
        default:
            completionHandler()
        }
    }

    /// The scene gets a delegate of its own for the Home Screen quick actions chosen while the app runs; one that
    /// launched the app arrives here.
    func application(
        _ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem { QuickActions.handle(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = ReadiLeafSceneDelegate.self
        return configuration
    }

    /// iOS handed the install a push token — only when its signing profile carries the entitlement: a distribution
    /// certificate does (FlareStore's Basic, Pro, Premium), a free or shared one does not (`Push`).
    func application(
        _ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Push.shared.registered(token: deviceToken)
    }

    /// The install has no push entitlement: it runs as before, told by the app's own polling.
    func application(
        _ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        Push.shared.failed(error)
    }

    /// A push behind the app: BookMaster has something new, so the app looks and tells it through the one path
    /// everything else does (`Notifier`). A foreground push never gets here — the app's own poll covers that. iOS
    /// keeps the app awake until its handler is called.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        Push.shared.received(userInfo) { completionHandler(.newData) }
    }
}

@main
struct ReadiLeafApp: App {
    @UIApplicationDelegateAdaptor(ReadiLeafAppDelegate.self) private var appDelegate
    @StateObject private var library = LibraryStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Log.install()
        PTAppearance.install()
        // downloads iOS finished (or is still running) for books from Google Drive
        DriveDownloads.shared.reconnect()
        // and for neural voices — the same background-session pickup
        NeuralVoiceStore.shared.reconnect()
        // taps on a suggestion notification come back through here
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        // iOS wants a background task's handler registered before launch ends
        AutoBackup.register()
    }

    /// A file handed to the app ("Open in ReadiLeaf" from Files, Mail, the share sheet): added to the library, and the
    /// library says what came in.
    static func addOpened(_ url: URL, library: LibraryStore) {
        Task {
            let added = await library.add([url])
            if !added.isEmpty { IntentRouter.shared.request = .added(added) }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                // "Open in ReadiLeaf" from Files, Mail, the share sheet…
                // and `readileaf://link?code=…`, BookMaster's pair flow coming home.
                .onOpenURL { url in
                    if let target = BMDeepLink.parse(url) {
                        // a `readileaf://open` address: the chat, or a page of one of the web apps
                        IntentRouter.shared.request = .openSuite(target)
                    } else if url.scheme == BookMasterLinker.scheme {
                        // The in-app sheet normally consumes this. A code that
                        // arrives here is only good if this app started a link —
                        // otherwise a web page could link the device to its own account.
                        guard BookMasterLinker.shared.pending,
                              let code = BookMasterLinker.code(from: url)
                        else { return }
                        Task { try? await BookMaster.shared.redeem(code: code) }
                    } else {
                        // only a file is a book. Anything else a scheme hands the app — a web link, another app's
                        // address — used to go to the importer and come back as "Couldn't Add a File" for a book
                        // nobody ever picked.
                        guard url.isFileURL else {
                            Log.event("open", "left a \(url.scheme ?? "scheme-less") address alone: only files are added")
                            return
                        }
                        Log.event("open", "handed \(url.lastPathComponent)")
                        Self.addOpened(url, library: library)
                    }
                }
                // a tapped Spotlight result
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    if let raw = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                       let id = UUID(uuidString: raw)
                    {
                        IntentRouter.shared.request = .open(id)
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    Log.event("lifecycle", "scene → \(String(describing: phase))")
                    #if DEBUG
                    // CI's Open-in run (Tools/simulator-shots.sh, 95 and 96): a file handed in on the way back
                    DebugScenario.phase(phase, library: library)
                    #endif
                    switch phase {
                    case .active:
                        Log.markForeground()
                        // a voice that went on behind another app: ten seconds on, the log says if its page kept up
                        ReadAloud.checkUpSoon()
                        BackgroundKeepAlive.shared.update(background: false)
                        library.refreshMissing()
                    case .background:
                        library.flushSaves()
                        Log.markBackground()
                        Task { await BookMaster.shared.beat(leaving: true) }
                        Notifier.shared.scheduleRefresh()
                        BackgroundKeepAlive.shared.update(background: true)
                        QuickActions.update(library)
                        AutoBackup.shared.scheduleBackground()
                        // the app's own notifications stay in iOS's hands — the nights and plan mornings it lined up
                        // are what tells the reader while the app is closed
                    default: break
                    }
                }
                // The heartbeat has its own task so the slow work below never delays
                // it: BookMaster counts you as here for two minutes after a beat, and
                // a missed one gets a single retry so a dropped request never gaps the
                // window. Keyed on "not in the background", so a brief .inactive
                // (Control Center, an alert) does not cancel and restart anything.
                .task(id: scenePhase != .background) {
                    guard scenePhase != .background else { return }
                    await BookMaster.shared.beat()
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(LowPower.on ? 120 : 90))
                        guard !Task.isCancelled else { return }
                        if await !BookMaster.shared.beat() {
                            try? await Task.sleep(for: .seconds(8))
                            guard !Task.isCancelled else { return }
                            await BookMaster.shared.beat()
                        }
                    }
                }
                // While the app is open, look for what is new now and then, so a banner says it at once. (Behind the
                // app, `BackgroundKeepAlive` does the looking, when the reader has asked for it.)
                .task(id: scenePhase == .active) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(BMKeepAlive.foregroundPollInterval(lowPower: LowPower.on)))
                        guard !Task.isCancelled else { return }
                        await Notifier.shared.refresh(notify: false)
                    }
                }
                // the one-off sync on coming to the front
                .task(id: scenePhase != .background) {
                    guard scenePhase != .background else { return }
                    DriveDownloads.shared.attach(library)
                    await BookMaster.shared.flush()
                    await FolderWatcher.shared.scan(library: library)
                    await DriveSync.shared.scanIfDue(library: library)
                    // books named alike since the last look (the lookup runs on a few at a time, and from their page)
                    library.joinDrivePieces()
                    // the shelf pull (and the cover sync it starts) is the expensive part: every few minutes, not every
                    // foreground
                    if BookMaster.shared.autoPullDue() {
                        await BookMaster.shared.pullShelf(into: library)
                    }
                    await Notifier.shared.refresh(notify: false)
                    // the app's own notifications ahead of time: the reminder's nights and each plan's morning. The
                    // library is attached here, so a sitting can make them again on its own (`ReadingLog.record`)
                    Reminders.shared.attach(library)
                    await Reminders.shared.refresh()
                    // the push token: asked once per launch, on an install whose certificate carries the entitlement
                    Push.shared.refresh()
                    SpotlightIndexer.shared.libraryChanged(library)
                    QuickActions.update(library)
                    // last: a backup of a big library takes a while, and nothing above waits on it. Its own task, not
                    // this one: this one is cancelled the moment the app leaves the screen, which cut every backup to
                    // Drive off mid-upload; on its own it carries on with the time iOS lends it (`BackupTimeGrant`),
                    // and `running` keeps a second one from starting on the next return
                    Task { await AutoBackup.shared.runIfDue(library: library) }
                    // an audiobook's square art gives way to the physical book's jacket; in its own task, as the backup is
                    Task { await CoverFinder.portraitCovers(library: library) }
                }
        }
        // iOS's own background refresh (a scene modifier): look for new
        // suggestions and announce them
        .backgroundTask(.appRefresh(Notifier.refreshTaskID)) {
            await Notifier.shared.backgroundRefresh()
        }
    }
}
