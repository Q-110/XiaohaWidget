import SwiftUI

struct PhoneLoginView: View {
    @ObservedObject var viewModel: BatteryViewModel
    let configuration: XiaohaSession

    private enum Operation { case send, verify, list, activate }
    @Environment(\.dismiss) private var dismiss
    @AppStorage("smsResendDeadline") private var resendDeadline = 0.0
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
            Section {
                HStack {
                    TextField("手机号", text: $mobile)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                        .onChange(of: mobile) { _, _ in resetVerification() }

                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let seconds = Self.remaining(until: resendDeadline, at: Date())
                        Button(seconds > 0 ? "\(seconds)s" : (resendDeadline == 0 ? "获取验证码" : "重新获取")) {
                            let now = Date()
                            guard operation == nil, Self.remaining(until: resendDeadline, at: now) == 0 else { return }
                            resendDeadline = now.timeIntervalSince1970 + 60
                            resetVerification()
                            operation = .send
                        }
                        .buttonStyle(.borderless)
                        .monospacedDigit()
                        .disabled(seconds > 0 || mobile.range(of: #"^1[0-9]{10}$"#, options: .regularExpression) == nil)
                    }
                }
                TextField("验证码", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .disabled(challenge == nil || pendingSession != nil)
                Button("验证并查询电池") {
                    operation = pendingSession == nil ? .verify : .list
                }
                .disabled(pendingSession == nil && (challenge == nil || code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                Picker("电池编号", selection: $selectedNumber) {
                    Text("请选择").tag("")
                    ForEach(batteryNumbers, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                .disabled(batteryNumbers.isEmpty)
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
        .safeAreaInset(edge: .bottom) {
            Button { operation = .activate } label: {
                Text("确认").frame(maxWidth: .infinity)
            }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .padding()
                .background(.bar)
                .disabled(operation != nil || pendingSession == nil || !batteryNumbers.contains(selectedNumber))
        }
        .navigationTitle("手机号登录")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: operation) {
            guard let operation else { return }
            await run(operation)
        }
    }

    nonisolated static func remaining(until deadline: TimeInterval, at now: Date) -> Int {
        max(0, Int(ceil(deadline - now.timeIntervalSince1970)))
    }

    private func resetVerification() {
        challenge = nil
        pendingSession = nil
        batteryNumbers = []
        selectedNumber = ""
        feedback = ""
        code = ""
    }

    @MainActor private func run(_ action: Operation) async {
        let client = XiaohaAPIClient.shared
        var stage = ""
        defer { operation = nil }
        do {
            if action == .send {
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
                selectedNumber = ""
                batteryNumbers = []
                stage = "查询绑定电池"
                feedback = "正在查询绑定电池"
                let numbers = try await client.boundBatteries(session: candidate)
                try Task.checkCancellation()
                let choice = try BatteryLoginChoice(numbers: numbers, previous: configuration.batteryNo)
                batteryNumbers = choice.numbers
                selectedNumber = choice.preferred ?? ""
                feedback = ""
                return
            }
            candidate.batteryNo = selectedNumber
            stage = "验证电池并保存登录"
            feedback = "正在验证电池数据"
            try await viewModel.activatePhoneSession(candidate)
            dismiss()
        } catch {
            if !Task.isCancelled { feedback = "\(stage)失败 · \(error.localizedDescription)" }
        }
    }
}
