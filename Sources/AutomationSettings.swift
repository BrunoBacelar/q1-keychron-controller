import SwiftUI
import AppKit

struct AutomationSettingsView: View {
    @ObservedObject var model: LightingModel
    @State private var draft = DailyProfileSchedule()
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Automatizações").font(.system(size: 17, weight: .semibold))
            Toggle("Reconexão automática", isOn: Binding(get: { model.autoReconnectEnabled }, set: model.setAutoReconnect))
                .accessibilityIdentifier("autoReconnect")
            Text("Retoma a última ligação ao abrir a app e ao acordar o Mac.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if model.automationSuspended {
                Text("A comunicação foi interrompida. A app voltará a tentar automaticamente; usa Atualizar para tentar já.").font(.system(size: 11)).foregroundStyle(.orange)
            }
            Divider()
            Toggle("Avisos de bateria aos 20% e 10%", isOn: Binding(get: { model.batteryAlertsEnabled }, set: model.setBatteryAlerts))
                .accessibilityIdentifier("batteryAlerts")
            HStack {
                Button("Testar aviso") { model.testBatteryNotification() }.accessibilityIdentifier("testBatteryAlert")
                if !model.notificationAuthorized {
                    Button("Definições") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!) }
                }
            }.font(.system(size: 12))
            if let text = model.notificationMessage { Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Divider()
            Toggle("Perfis por horário", isOn: $draft.enabled).accessibilityIdentifier("scheduleEnabled")
            VStack(spacing: 12) {
                slot("Durante o dia", minute: $draft.dayMinute, profile: $draft.dayProfileID, identifier: "day")
                slot("À noite", minute: $draft.nightMinute, profile: $draft.nightProfileID, identifier: "night")
            }.disabled(!draft.enabled)
            HStack {
                Text("Hora local do Mac").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("Guardar horários") { _ = model.saveSchedule(draft) }.accessibilityIdentifier("saveSchedule")
            }
            if let text = model.scheduleMessage { Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Text("Uma alteração manual mantém-se até à próxima mudança de horário.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.switch).controlSize(.small)
        .padding(20).frame(width: 350)
        .preferredColorScheme(.dark)
        .onAppear { draft = model.schedule }
    }
    private func slot(_ title: String, minute: Binding<Int>, profile: Binding<UUID?>, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 12, weight: .medium))
                Spacer()
                DatePicker(title, selection: Binding(get: {
                    Calendar.current.date(bySettingHour: minute.wrappedValue / 60, minute: minute.wrappedValue % 60, second: 0, of: Date()) ?? Date()
                }, set: { date in
                    minute.wrappedValue = Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
                }), displayedComponents: .hourAndMinute)
                    .labelsHidden().datePickerStyle(.field).accessibilityIdentifier(identifier + "Time")
            }
            Picker("Perfil", selection: profile) {
                Text("Escolher perfil…").tag(UUID?.none)
                ForEach(model.profiles) { p in Text(p.name).tag(Optional(p.id)) }
            }.accessibilityIdentifier(identifier + "Profile")
        }
    }
}
