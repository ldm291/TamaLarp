import SwiftUI
import AppKit

/// Khung phiên BLE dùng chung (Catalogue & Marriage):
/// hướng dẫn kết nối 2 dòng rõ ràng, Connect / Refresh, cảnh báo lỗi kèm Retry,
/// thanh tiến độ, tốc độ gửi và nhật ký.
struct BLEPanel: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var session: BLESessionViewModel
    var defaultFlow: BLEFlowKind = .download
    @State private var showDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if state.device.isConnected {
                    Label(state.t("Đã kết nối", "Connected"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.callout.bold())
                    Button(state.t("Ngắt", "Disconnect")) { state.device.disconnect() }
                        .disabled(session.isBusy)
                } else {
                    Button {
                        session.run {
                            let ok = await state.device.connect()
                            if ok { return (state.t("Đã kết nối!", "Connected!"), nil) }
                            let msg = BLESessionViewModel.connectFailureMessage(state.device.lastConnectError, language: state.uiLanguage)
                            return (state.t("Kết nối thất bại.", "Connection failed."), msg)
                        }
                    } label: {
                        Label(state.t("Kết nối", "Connect"), systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(session.isBusy)
                    Button { session.refreshAndConnect(device: state.device, language: state.uiLanguage) } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(state.t("Làm mới kết nối BLE", "Refresh BLE connection"))
                    .disabled(session.isBusy)
                    Text(state.t("Chưa kết nối", "Not connected"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if session.isBusy { ProgressView().controlSize(.small) }
                if !session.statusText.isEmpty {
                    Text(session.statusText)
                        .font(.caption)
                        .foregroundStyle(session.errorMessage == nil ? Color.secondary : Color.red)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if session.isBusy || session.progress > 0 {
                    ProgressView(value: Double(session.progress), total: 100)
                        .frame(maxWidth: 180)
                }
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { showDetails.toggle() }
                } label: {
                    Label(showDetails ? state.t("Ẩn chi tiết", "Hide details") : state.t("Hướng dẫn & log", "Help & log"),
                          systemImage: showDetails ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if showDetails {
                instructionBlock
                if let errorMessage = session.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        Text(errorMessage).font(.caption).lineLimit(2)
                        Spacer()
                        Button(state.t("Thử lại", "Retry")) {
                            session.refreshAndConnect(device: state.device, language: state.uiLanguage)
                        }
                        .controlSize(.small)
                        .disabled(session.isBusy)
                    }
                    .padding(6)
                    .background(Color.red.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                HStack(spacing: 8) {
                    Text(state.t("Gửi: 15 ms", "Send: 15 ms")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(state.t("Xoá log", "Clear Log")) { session.logLines.removeAll() }
                        .controlSize(.small).disabled(session.logLines.isEmpty)
                    Button(state.t("Lưu log…", "Save Log…")) {
                        AppState.saveData(Data(session.logLines.joined(separator: "\n").utf8), suggestedName: "transfer-log.txt")
                    }
                    .controlSize(.small).disabled(session.logLines.isEmpty)
                }
                ScrollView {
                    Text(session.logLines.joined(separator: "\n"))
                        .font(.system(.caption2, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(5)
                        .textSelection(.enabled)
                }
                .frame(minHeight: 48, maxHeight: 120)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.2)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.secondary.opacity(0.18)))
        .onAppear { session.bind(device: state.device) }
    }

    @ViewBuilder
    private var instructionBlock: some View {
        if state.device.isConnected {
            let flow = session.activeFlow ?? defaultFlow
            let reminder = flow == .download
                ? state.t(
                    "Đã kết nối — trên máy chọn Connection → App → Download để nhận vật phẩm.",
                    "Connected — on Tamagotchi select Connection → App → Download to receive items."
                )
                : state.t(
                    "Đã kết nối — trên máy chọn Connection → App → Visit để thăm / kết hôn.",
                    "Connected — on Tamagotchi select Connection → App → Visit to visit / marry."
                )
            HStack(spacing: 6) {
                Image(systemName: "info.circle").foregroundStyle(.secondary)
                Text(reminder)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            let hl = session.highlightedFlow
            VStack(alignment: .leading, spacing: 2) {
                instructionLine(
                    path: "Connection → App → Download",
                    purpose: state.t("để chuyển vật phẩm (luồng Send Item ở Catalogue & Studio)",
                                     "to transfer items (Catalogue & Studio Send Item)"),
                    isBold: hl == .download
                )
                instructionLine(
                    path: "Connection → App → Visit",
                    purpose: state.t("để chuyển nhân vật / kết hôn (luồng Visit / Marry ở Marriage)",
                                     "for character / marriage (Marriage Visit / Marry)"),
                    isBold: hl == .visit
                )
            }
        }
    }

    private func instructionLine(path: String, purpose: String, isBold: Bool) -> some View {
        HStack(spacing: 4) {
            Text("•")
            Text("\(path) — \(purpose)")
        }
        .font(.caption)
        .fontWeight(isBold ? .bold : .regular)
        .foregroundStyle(isBold ? Color.primary : Color.secondary)
    }
}
