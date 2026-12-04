import SwiftUI

struct PhoneLoginView: View {
    @ObservedObject var viewModel: BatteryViewModel
    let configuration: XiaohaSession

    private enum Operation { case send, verify, list, activate }
    @State private var operation: Operation?
    @State private var mobile = ""
    @State private var code = ""
    @State private var challenge: String?
    @State private var pendingSession: XiaohaSession?
    @State private var batteryNumbers: [String] = []
    @State private var selectedNumber = ""
    @State private var feedback = ""

    var body: some View {
        Form {
            Section("哈啰账号") {
                TextField("手机号", text: $mobile)
                    .keyboardType(.numberPad)
                    .textContentType(.telephoneNumber)
                    .onChange(of: mobile) { _, _ in
                        challenge = nil
                        pendingSession = nil
                        batteryNumbers = []
                        selectedNumber = ""
                        feedback = ""
                        code = ""
                    }
                if pendingSession == nil {
                    Button(challenge == nil ? "获取验证码" : "重新获取验证码") { operation = .send }
                        .disabled(mobile.range(of: #"^1[0-9]{10}$"#, options: .regularExpression) == nil)
                    if challenge != nil {
                        TextField("短信验证码", text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                        Button("验证并查询电池") { operation = .verify }
                            .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            if pendingSession != nil {
                Section("绑定电池") {
                    if batteryNumbers.isEmpty {
                        Button("重新查询绑定电池") { operation = .list }
                    } else {
                        Picker("电池编号", selection: $selectedNumber) {
                            Text("请选择").tag("")
                            ForEach(batteryNumbers, id: \.self) { Text($0).tag($0) }
                        }
                        Button("验证并使用此电池") { operation = .activate }
                            .disabled(selectedNumber.isEmpty)
                    }
                }
            }
            if !feedback.isEmpty {
                Section {
                    HStack {
                        if operation != nil { ProgressView() }
                        Text(feedback)
                    }
                }
            }
        }
        .disabled(operation != nil)
        .navigationTitle("手机号登录")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: operation) {
            guard let operation else { return }
            await run(operation)
        }
    }

    @MainActor private func run(_ action: Operation) async {
        let client = XiaohaAPIClient.shared
        var stage = ""
        defer { operation = nil }
        do {
            if action == .send {
                guard configuration.hasProtocolKeys, configuration.effectiveAESKey.utf8.count == 16 else {
                    feedback = "请先在账号与配置中导入电池协议密钥"
                    return
                }
                stage = "发送验证码"
                feedback = "正在发送验证码"
                let identifier = try await client.sendLoginCode(to: mobile)
                try Task.checkCancellation()
                challenge = identifier
                code = ""
                feedback = "验证码已发送，请查看手机短信"
                return
            }
            if action == .verify, let challenge {
                stage = "验证短信"
                feedback = "正在验证短信"
                let verified = try await client.verifyLoginCode(
                    code.trimmingCharacters(in: .whitespacesAndNewlines), mobile: mobile,
                    challenge: challenge, configuration: configuration
                )
                try Task.checkCancellation()
                pendingSession = verified
                code = ""
            }
            guard var candidate = pendingSession else { return }
            if action != .activate {
                stage = "查询绑定电池"
                feedback = "正在查询绑定电池"
                let numbers = try await client.boundBatteries(session: candidate)
                try Task.checkCancellation()
                let choice = try BatteryLoginChoice(numbers: numbers, previous: configuration.batteryNo)
                batteryNumbers = choice.numbers
                guard let preferred = choice.preferred else {
                    feedback = ""
                    return
                }
                selectedNumber = preferred
            }
            candidate.batteryNo = selectedNumber
            stage = "验证电池并保存登录"
            feedback = "正在验证电池数据"
            try await viewModel.activatePhoneSession(candidate)
        } catch {
            if !Task.isCancelled { feedback = "\(stage)失败 · \(error.localizedDescription)" }
        }
    }
}
