import SwiftUI

/**
 * 小哈智电主应用入口 处理桌面小组件深链跳转与后台自动停采
 */
@main
struct XiaohaBatteryApp: App {
    @StateObject private var viewModel = BatteryViewModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var navigationPath = NavigationPath()

    var body: some Scene {
        WindowGroup {
            BatteryOverviewView(viewModel: viewModel, navigationPath: $navigationPath)
                .onOpenURL { url in
                    if url.scheme?.lowercased() == "xiaohabattery" {
                        navigationPath = NavigationPath()
                        if viewModel.hasConfiguredSession && !viewModel.isRecording {
                            Task { await viewModel.refresh(includeDetail: true) }
                        }
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    viewModel.handleScenePhaseChange(newPhase)
                }
        }
    }
}
