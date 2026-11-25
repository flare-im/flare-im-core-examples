import FlareImCoreApp
import SwiftUI

@main
struct FlareImCoreAppRunner: App {
    #if os(iOS)
    // 推送的系统回调只到应用代理；它在启动返回之前把推送接上。
    @UIApplicationDelegateAdaptor(FlareImCoreAppDelegate.self) private var appDelegate
    #endif

    var body: some Scene {
        WindowGroup {
            FlareImCoreRootView()
        }
    }
}
