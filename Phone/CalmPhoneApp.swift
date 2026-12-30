import SwiftUI
import UIKit

final class PhoneAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        PhoneSleepSync.shared.start()
        return true
    }
}

@main
struct CalmPhoneApp: App {
    @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var delegate
    @StateObject private var sync = PhoneSleepSync.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab: Int = {
        #if DEBUG && targetEnvironment(simulator)
        if PreviewRecords.enabled, let selection = ProcessInfo.processInfo.environment["ZHIXI_PREVIEW_TAB"],
           let index = Int(selection), (0...2).contains(index) { return index }
        #endif
        // Default only on a cold launch. Resuming keeps the user's current task.
        return 1
    }()

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                NavigationStack {
                    SleepHome(sync: sync)
                }
                .tag(0)
                .tabItem { Label("睡眠", systemImage: "bed.double.fill") }

                NavigationStack {
                    PhonePressureHome()
                }
                .tag(1)
                .tabItem { Label("压力", systemImage: "waveform.path.ecg") }
                .accessibilityIdentifier("phonePulse")

                NavigationStack {
                    PhoneWaterHome()
                }
                .tag(2)
                .tabItem { Label("饮水记录", systemImage: "drop.fill") }
                .accessibilityIdentifier("phoneWater")
            }
            .tint(PhoneStyle.accent)
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active {
                    #if DEBUG && targetEnvironment(simulator)
                    if PreviewRecords.enabled { return }
                    #endif
                    JournalStore.shared.reload()
                    DrinkBridge.refresh()
                    if sync.didRequest { Task { _ = await sync.refresh() } }
                }
            }
        }
    }
}

enum PhoneStyle {
    static let mint = solid(0x86D7B8)
    static let evergreen = solid(0x071E17)
    static let accent = adaptive(light: 0x17644F, dark: 0x86D7B8)
    static let ink = adaptive(light: 0x10261F, dark: 0xEFF8F3)
    static let muted = adaptive(light: 0x4F625A, dark: 0xA5BDB3)
    static let background = adaptive(light: 0xF0F5F2, dark: 0x060C09)
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x101D18)
    static let buttonText = adaptive(light: 0xFFFFFF, dark: 0x071E17)
    static let chartSecondary = adaptive(light: 0x739486, dark: 0x4C937B)

    static let heroGradient = LinearGradient(
        colors: [solid(0x164637), solid(0x0C3127), evergreen],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let buttonGradient = LinearGradient(
        colors: [solid(0x66B697), solid(0xA4E2C7), mint, solid(0x69B99E)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let ringColors = [solid(0x59B193), solid(0x9BE2C4), solid(0x6ABDA1), solid(0xB4EDD6)]

    private static func solid(_ rgb: Int) -> Color {
        Color(uiColor: uiColor(rgb))
    }

    private static func uiColor(_ rgb: Int) -> UIColor {
        UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    static func adaptive(light: Int, dark: Int) -> Color {
        Color(uiColor: UIColor { traits in
            uiColor(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension View {
    func phoneCard(padding: CGFloat = 20) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PhoneStyle.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: PhoneStyle.ink.opacity(0.035), radius: 9, y: 3)
    }

    func phonePage() -> some View {
        self.frame(maxWidth: 630)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
            .foregroundStyle(PhoneStyle.ink)
    }
}

struct WatchSyncSheet: View {
    @ObservedObject var sync: PhoneSleepSync
    @Environment(\.dismiss) private var dismiss
    @State private var refreshing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(sync.watchMessage, systemImage: "applewatch").foregroundStyle(PhoneStyle.ink)
                    if let latest = sync.latest {
                        LabeledContent("最近读取", value: latest.generatedAt.formatted(.dateTime.month().day().hour().minute(.twoDigits)))
                        LabeledContent("可读睡眠日", value: "\(latest.records.count) 天")
                    }
                    if sync.didRequest {
                        Button(refreshing ? "正在读取…" : "立即同步") {
                            refreshing = true
                            Task {
                                _ = await sync.refresh()
                                refreshing = false
                            }
                        }
                        .disabled(refreshing || sync.requesting)
                        .accessibilityIdentifier("phoneSleepSync")
                    }
                } footer: {
                    Text("知息从这台 iPhone 的「健康」读取睡眠，手表联网后可接收睡眠摘要。")
                }

                Section("Apple 健康") {
                    Button(sync.didRequest ? "检查睡眠读取权限" : "允许读取睡眠") {
                        Task { await sync.requestAccess() }
                    }
                    .accessibilityIdentifier("phoneSleepAccess")
                    .disabled(sync.requesting || refreshing)
                    if let message = sync.readMessage { Text(message).font(.footnote) }
                    if let message = sync.backgroundMessage { Text(message).font(.footnote) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PhoneStyle.background)
            .navigationTitle("手表同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
}
