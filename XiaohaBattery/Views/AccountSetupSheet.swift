import SwiftUI
import UIKit

/**
 * 账号凭证设置 支持手机号登录 导入及复制
 */
struct AccountSetupSheet: View {
    @ObservedObject var viewModel: BatteryViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var batteryNo = ""
    @State private var token = ""
    @State private var ticket = ""
    @State private var cityCode = BuildDefaults.defaultCityCode
    @State private var version = BuildDefaults.defaultVersion
    @State private var appVersion = BuildDefaults.defaultAppVersion
    @State private var feedbackMessage: String?
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink("手机号登录") {
                        PhoneLoginView(viewModel: viewModel, configuration: configuration)
                    }
                }
                Section("快捷导入") {
                    Button {
                        pasteRequestBody()
                    } label: {
                        Label("从剪贴板导入", systemImage: "doc.on.clipboard")
                    }
                }

                Section("复制") {
                    Button {
                        copyCredentials()
                    } label: {
                        Label("复制账号凭证", systemImage: "doc.on.doc")
                    }
                }

                Section("账号凭证") {
                    credentialField("电池编号", text: $batteryNo)
                    credentialField("Token", text: $token)
                    credentialField("Ticket", text: $ticket)
                    credentialField("城市编码", text: $cityCode)
                }

                if let feedbackMessage {
                    Section {
                        Text(feedbackMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if viewModel.session != nil {
                    Section {
                        Button("清除本机凭证和缓存", role: .destructive) {
                            confirmClear = true
                        }
                    }
                }
            }
            .navigationTitle("账号与配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                }
            }
            .confirmationDialog("确认清除本机凭证和缓存？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清除", role: .destructive) {
                    viewModel.clearCredentialsAndCache()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
            .onAppear { loadCurrentSession() }
            .onChange(of: viewModel.session) { _, _ in loadCurrentSession() }
        }
    }

    private func loadCurrentSession() {
        guard let current = viewModel.session else { return }
        batteryNo = current.batteryNo
        token = current.token
        ticket = current.ticket
        cityCode = current.cityCode
        version = current.version
        appVersion = current.appVersion
    }

    private func credentialField(_ label: String, text: Binding<String>) -> some View {
        LabeledContent {
            TextField(label, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
        } label: { Text(label) }
    }

    private func pasteRequestBody() {
        guard let raw = UIPasteboard.general.string, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            feedbackMessage = "剪贴板为空，请先复制请求体或导出配置"
            return
        }
        do {
            let obj = try XiaohaCrypto.unwrapResponseObject(raw: raw, aesKey: BuildDefaults.aesKey)
            let parsedToken = obj["token"]?.stringValue ?? ""
            let parsedTicket = obj["ticket"]?.stringValue ?? ""
            guard !parsedToken.isEmpty && !parsedTicket.isEmpty else {
                feedbackMessage = "缺少 Token 或 Ticket"
                return
            }
            token = parsedToken
            ticket = parsedTicket
            if let parsedBattery = obj["batteryNo"]?.stringValue, !parsedBattery.isEmpty {
                batteryNo = parsedBattery
            } else if let firstBattery = obj["batteries"]?.arrayValue?.first?.objectValue?["batteryNo"]?.stringValue,
                      !firstBattery.isEmpty {
                batteryNo = firstBattery
            }
            if let parsedCity = obj["cityCode"]?.stringValue, !parsedCity.isEmpty {
                cityCode = parsedCity
            }
            if let parsedVersion = obj["version"]?.stringValue, !parsedVersion.isEmpty {
                version = parsedVersion
            }
            if let parsedAppVersion = obj["appVersion"]?.stringValue, !parsedAppVersion.isEmpty {
                appVersion = parsedAppVersion
            }
            feedbackMessage = "已导入账号凭证，点保存生效"
        } catch {
            feedbackMessage = error.localizedDescription
        }
    }

    private func copyCredentials() {
        do {
            UIPasteboard.general.string = try configuration.encodedExportString()
            feedbackMessage = "已复制账号凭证"
        } catch {
            feedbackMessage = error.localizedDescription
        }
    }

    private var configuration: XiaohaSession {
        XiaohaSession(
            batteryNo: batteryNo,
            token: token,
            ticket: ticket,
            cityCode: cityCode,
            version: version,
            appVersion: appVersion
        )
    }

    private func save() {
        let candidate = configuration
        guard !candidate.batteryNo.isEmpty else {
            feedbackMessage = "请填写电池编号"
            return
        }
        guard !candidate.token.isEmpty && !candidate.ticket.isEmpty else {
            feedbackMessage = "请填写 Token 与 Ticket"
            return
        }
        do {
            try viewModel.saveSession(candidate)
            dismiss()
        } catch {
            feedbackMessage = error.localizedDescription
        }
    }
}
