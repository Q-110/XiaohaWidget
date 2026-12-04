import SwiftUI
import UIKit
import UniformTypeIdentifiers

/**
 * 账号凭证与协议配置页 支持导入 Scriptable 脚本 粘贴请求体及手动填写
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
    @State private var host = BuildDefaults.defaultHost
    @State private var aesKey = ""
    @State private var signKey = ""
    @State private var feedbackMessage: String?
    @State private var isPickingScriptFile = false
    @State private var confirmClear = false

    private var hasBuiltInKeys: Bool {
        !BuildDefaults.aesKey.isEmpty && !BuildDefaults.signKey.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("快捷导入") {
                    Button {
                        pasteRequestBody()
                    } label: {
                        Label("粘贴小程序原始请求体", systemImage: "doc.on.clipboard")
                    }

                    Button {
                        isPickingScriptFile = true
                    } label: {
                        Label("从 Scriptable 脚本提取电池与密钥", systemImage: "folder")
                    }

                    Button {
                        pasteScriptableConfig()
                    } label: {
                        Label("从剪贴板脚本提取电池与密钥", systemImage: "doc.plaintext")
                    }
                }

                Section("账号凭证") {
                    TextField("电池编号", text: $batteryNo)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Token", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Ticket", text: $ticket)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("城市编码", text: $cityCode)
                        .keyboardType(.asciiCapableNumberPad)
                }

                Section("协议密钥") {
                    SecureField(hasBuiltInKeys ? "AES 密钥（留空使用内置）" : "AES 密钥（16 字节）", text: $aesKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(hasBuiltInKeys ? "签名密钥（留空使用内置）" : "签名密钥", text: $signKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("接口地址", text: $host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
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
            .fileImporter(
                isPresented: $isPickingScriptFile,
                allowedContentTypes: [.plainText, .sourceCode, .item],
                allowsMultipleSelection: false
            ) { result in
                handleScriptFile(result)
            }
            .confirmationDialog("确认清除本机凭证和缓存？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清除", role: .destructive) {
                    viewModel.clearCredentialsAndCache()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
            .onAppear {
                loadCurrentSession()
            }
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
        host = current.host
        aesKey = current.aesKey
        signKey = current.signKey
    }

    private func effectiveAESKeyForImport() -> String {
        let trimmed = aesKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? BuildDefaults.aesKey : trimmed
    }

    private func pasteRequestBody() {
        guard let raw = UIPasteboard.general.string, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            feedbackMessage = "剪贴板为空，请先复制原始请求体"
            return
        }
        do {
            let obj = try XiaohaCrypto.unwrapResponseObject(raw: raw, aesKey: effectiveAESKeyForImport())
            guard let parsedToken = obj["token"]?.stringValue, !parsedToken.isEmpty,
                  let parsedTicket = obj["ticket"]?.stringValue, !parsedTicket.isEmpty else {
                feedbackMessage = "请求体不含 token / ticket"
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
            feedbackMessage = "已填入请求体凭证，核对后点右上角保存"
        } catch {
            if effectiveAESKeyForImport().isEmpty {
                feedbackMessage = "检测到密文请求体，请先导入 Scriptable 脚本提取密钥或填写 AES 密钥"
            } else {
                feedbackMessage = "无法解析请求体 · \(error.localizedDescription)"
            }
        }
    }

    private func pasteScriptableConfig() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            feedbackMessage = "剪贴板为空"
            return
        }
        applyExtractedScript(text)
    }

    private func handleScriptFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                applyExtractedScript(text)
            } else {
                feedbackMessage = "读取脚本文件失败"
            }
        case .failure(let error):
            feedbackMessage = "打开文件失败 · \(error.localizedDescription)"
        }
    }

    private func applyExtractedScript(_ text: String) {
        let extracted = XiaohaCrypto.parseScriptableConfig(from: text)
        var hitCount = 0
        if let value = extracted.batteryNo, !value.isEmpty { batteryNo = value; hitCount += 1 }
        if let value = extracted.cityCode, !value.isEmpty { cityCode = value; hitCount += 1 }
        if let value = extracted.host, !value.isEmpty { host = value; hitCount += 1 }
        if let value = extracted.aesKey, !value.isEmpty { aesKey = value; hitCount += 1 }
        if let value = extracted.signKey, !value.isEmpty { signKey = value; hitCount += 1 }
        feedbackMessage = hitCount > 0 ? "已从脚本提取 \(hitCount) 项配置" : "未在文本中找到电池或密钥常量"
    }

    private func save() {
        let candidate = XiaohaSession(
            batteryNo: batteryNo,
            token: token,
            ticket: ticket,
            cityCode: cityCode,
            version: version,
            appVersion: appVersion,
            host: host,
            aesKey: aesKey,
            signKey: signKey
        )
        guard !candidate.batteryNo.isEmpty else {
            feedbackMessage = "请填写电池编号"
            return
        }
        guard !candidate.token.isEmpty && !candidate.ticket.isEmpty else {
            feedbackMessage = "请填写 Token 与 Ticket"
            return
        }
        guard candidate.hasProtocolKeys else {
            feedbackMessage = "请先填入或导入 AES 密钥与签名密钥"
            return
        }
        guard Data(candidate.effectiveAESKey.utf8).count == 16 else {
            feedbackMessage = "AES 密钥长度必须为 16 字节"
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
