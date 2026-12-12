import SwiftUI
import AppKit

struct PanelView: View {
    @ObservedObject var model: LightingModel
    var onSizeChange: ((CGSize) -> Void)? = nil
    @State private var creating = false
    @State private var automationSettings = false
    @State private var profileName = ""
    @State private var renaming: Profile?
    @State private var renameText = ""
    @FocusState private var nameFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let accent = Color(red: 0.98, green: 0.65, blue: 0.43)
    var body: some View {
        VStack(spacing: 16) {
            header
            HStack(spacing: 10) {
                Label("Modo", systemImage: "laptopcomputer").font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.78))
                Spacer()
                HStack(spacing: 3) {
                    modeButton("Mac", mode: 0)
                    modeButton("Windows", mode: 2)
                }
                .padding(3)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
                .frame(width: 208)
                .disabled(!model.connected || model.osMode == nil || model.osBusy)
                .accessibilityElement(children: .contain).accessibilityIdentifier("osMode")
            }
            KeyboardPreview(lighting: model.lighting, connected: model.connected, animate: model.panelVisible)
                .frame(height: 106)
                .padding(12)
                .background(.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 18))
                .accessibilityLabel("Pré-visualização ilustrativa do efeito \(Effect.name(model.lighting.effect))")
            VStack(spacing: 14) {
                HStack {
                    Label("Iluminação", systemImage: "lightbulb.led.fill").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Toggle("Iluminação", isOn: Binding(get: { model.lighting.effect != 0 }, set: model.setPower))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small).accessibilityIdentifier("power")
                }
                HStack {
                    Text("Efeito").foregroundStyle(Color.white.opacity(0.78))
                    Spacer(minLength: 8)
                    Picker("Efeito", selection: Binding(get: { model.displayedEffect }, set: model.setEffect)) {
                        ForEach(Effect.all) { Text($0.name).tag($0.id) }
                    }.labelsHidden().pickerStyle(.menu).frame(maxWidth: 220).accessibilityIdentifier("effect")
                }.font(.system(size: 13))
                control("Brilho", symbol: "sun.max.fill", path: \.brightness, identifier: "brightness")
                if Effect.usesColor(model.displayedEffect) {
                    HStack(spacing: 9) {
                        Image(systemName: "paintpalette.fill").foregroundStyle(Color.white.opacity(0.78)).frame(width: 16)
                        Text("Cor").font(.system(size: 13)).frame(width: 78, alignment: .leading)
                        Slider(value: Binding(get: { Double(model.lighting.hue) }, set: { model.set(\.hue, $0) }), in: 0...255)
                            .tint(model.color).accessibilityLabel("Tonalidade").accessibilityIdentifier("hue")
                        ColorPicker("Escolher cor", selection: Binding(get: { model.color }, set: model.setColor), supportsOpacity: false)
                            .labelsHidden().frame(width: 28).accessibilityIdentifier("color")
                    }
                    control("Saturação", symbol: "drop.halffull", path: \.saturation, identifier: "saturation")
                }
                control("Velocidade", symbol: "speedometer", path: \.speed, identifier: "speed")
                if !Effect.usesColor(model.displayedEffect) {
                    Text("Este efeito usa as suas próprias cores.")
                        .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.78)).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.disabled(!model.connected)
            Divider().opacity(0.5)
            profiles
            Divider().opacity(0.5)
            VStack(spacing: 10) {
                if model.bluetoothActive {
                    HStack {Text("Bluetooth ativo").font(.system(size:11));Spacer();Button("Usar USB") {model.deactivateBluetooth()}.buttonStyle(.glass).disabled(model.connectionControlsBusy)}
                } else if model.bluetoothAuthorized && model.bluetoothFirmwareReady {
                    HStack {Text("Bluetooth disponível").font(.system(size:11));Spacer();Button("Ligar Bluetooth") {model.activateBluetooth()}.buttonStyle(.glass).disabled(model.connectionControlsBusy).accessibilityIdentifier("connectBluetooth")}
                } else if model.bluetoothAuthorized {
                    Text("Liga o teclado por cabo para preparar o controlo Bluetooth.").font(.system(size:11)).foregroundStyle(Color.white.opacity(0.85))
                } else if !model.bluetoothAuthorized {
                    HStack(alignment:.top,spacing:8) {
                        Text("Autoriza Q1 Keychron Controller em Monitorização de Entrada para retomar a ligação Bluetooth escolhida.")
                            .font(.system(size:11)).foregroundStyle(Color.white.opacity(0.85))
                        Button("Definições") { model.authorizeBluetooth() }
                            .buttonStyle(.glass).accessibilityIdentifier("authorizeBluetooth")
                    }
                }
                Button { automationSettings.toggle() } label: {
                    Label("Automatizações", systemImage: "clock.arrow.circlepath").frame(maxWidth: .infinity)
                }.buttonStyle(.glass).accessibilityIdentifier("automationSettings")
                    .popover(isPresented: $automationSettings) { AutomationSettingsView(model: model) }
                HStack {
                    Text("Abrir ao iniciar sessão").font(.system(size: 11))
                    Spacer()
                    Toggle("Abrir ao iniciar sessão", isOn: Binding(get: { model.launchEnabled }, set: model.setLaunch))
                        .labelsHidden().toggleStyle(.switch).controlSize(.mini).accessibilityIdentifier("launchAtLogin")
                }
                if let error = model.launchMessage {
                    HStack(alignment: .top) {
                        Text(error).font(.system(size: 11)).foregroundStyle(.orange)
                        if error.contains("Autoriza") {
                            Button("Abrir") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!) }
                        }
                    }
                }
                HStack(spacing: 8) {
                    Text(model.message)
                        .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.78)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        .help(model.message)
                    Button { model.refresh(force: true) } label: { Image(systemName: "arrow.clockwise").foregroundStyle(Color.white.opacity(0.9)) }
                        .help("Atualizar definições do teclado").accessibilityLabel("Atualizar").accessibilityIdentifier("refresh")
                    Button { model.quit() } label: { Image(systemName: "power").foregroundStyle(Color.white.opacity(0.9)) }
                        .help("Sair do Q1 Keychron Controller").accessibilityLabel("Sair").accessibilityIdentifier("quit")
                }.buttonStyle(.borderless)
                if !model.connected && !model.message.contains("Liga o Q1") && !model.message.contains("procurar") {
                    Text(model.message).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(20).frame(width: 382)
        .tint(accent)
        .preferredColorScheme(.dark)
        .foregroundStyle(Color.white)
        .background(GeometryReader { proxy in Color.clear.preference(key:PanelSizeKey.self,value:proxy.size) })
        .onPreferenceChange(PanelSizeKey.self) { onSizeChange?($0) }
        .onAppear { model.refresh(force: true); model.refreshLaunchStatus() }
        .alert("Mudar nome do perfil", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nome", text: $renameText)
            Button("Cancelar", role: .cancel) { renaming = nil }
            Button("Guardar") { if let p = renaming { model.renameProfile(p, name: renameText) }; renaming = nil }
        }
    }
    private func modeButton(_ title: String, mode: Int) -> some View {
        let selected = model.osMode == mode
        return Button { model.setOS(mode) } label: {
            Text(title).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(selected ? 1 : 0.82))
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(selected ? accent.opacity(0.24) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? accent.opacity(0.8) : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Modo \(title)")
        .accessibilityValue(selected ? "Selecionado" : "")
        .accessibilityIdentifier(mode == 0 ? "mode-mac" : "mode-windows")
    }
    private var header: some View {
        HStack(spacing: 11) {
            Image(systemName: "keyboard.fill").font(.system(size: 22, weight: .medium))
                .foregroundStyle(accent).frame(width: 45, height: 45)
                .glassEffect(.regular.tint(accent.opacity(0.12)), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text("Q1 Keychron Controller").font(.system(size: 20, weight: .semibold, design: .rounded))
                HStack(spacing: 5) {
                    Circle().fill(model.connected ? Color.green : .orange).frame(width: 5, height: 5)
                    Text(model.status).font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.78))
                }.accessibilityElement(children: .combine).accessibilityIdentifier("connectionStatus")
            }
            Spacer()
            VStack(alignment:.trailing,spacing:5) {
                Text("Q1 PRO").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1).foregroundStyle(Color.white.opacity(0.78))
                Label(model.batteryText,systemImage:model.batterySymbol)
                    .font(.system(size:12,weight:.semibold)).monospacedDigit()
                    .foregroundStyle(model.battery.percent.map{$0<20} == true ? Color.orange : Color.white)
                    .help(model.batteryHelp).accessibilityLabel("Bateria: \(model.batteryText)").accessibilityIdentifier("battery")
            }
        }
    }
    private func control(_ title: String, symbol: String, path: WritableKeyPath<Lighting, Int>, identifier: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(Color.white.opacity(0.78)).frame(width: 16)
            Text(title).font(.system(size: 13)).frame(width: 78, alignment: .leading)
            Slider(value: Binding(get: { Double(model.lighting[keyPath: path]) }, set: { model.set(path, $0) }), in: 0...255)
                .accessibilityLabel(title).accessibilityIdentifier(identifier)
            Text("\(Int((Double(model.lighting[keyPath: path])/255*100).rounded()))%")
                .monospacedDigit().font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.78)).frame(width: 34, alignment: .trailing)
        }
    }
    private var profiles: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("OS TEUS PERFIS").font(.system(size: 10, weight: .semibold)).tracking(1.4).foregroundStyle(Color.white.opacity(0.78))
                Spacer()
                Button { creating.toggle(); nameFocused = creating } label: { Image(systemName: creating ? "xmark" : "plus") }
                    .buttonStyle(.borderless).accessibilityLabel(creating ? "Cancelar novo perfil" : "Novo perfil").accessibilityIdentifier("newProfile")
            }
            if creating {
                HStack {
                    TextField("Nome do perfil", text: $profileName).textFieldStyle(.roundedBorder).focused($nameFocused)
                        .onSubmit(saveProfile).accessibilityIdentifier("profileName")
                    Button("Guardar", action: saveProfile).buttonStyle(.glass).disabled(profileName.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("saveProfile")
                }
            }
            if model.profiles.isEmpty {
                Text("Guarda uma combinação de luz para a teres sempre à mão.").font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.78))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(model.profiles) { profile in
                            Button { model.applyProfile(profile) } label: {
                                HStack(spacing: 6) {
                                    Circle().fill(Color(hue: Double(profile.lighting.hue)/255, saturation: Double(profile.lighting.saturation)/255, brightness: 1)).frame(width: 7,height: 7)
                                    Text(profile.name).lineLimit(1)
                                    if profile.lighting == model.lighting { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                                }.font(.system(size: 12,weight: .medium))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                            }.buttonStyle(.plain)
                            .glassEffect(.regular, in: Capsule())
                            .overlay(Capsule().stroke(profile.lighting == model.lighting ? accent.opacity(0.85) : Color.white.opacity(0.18), lineWidth: 1))
                            .disabled(!model.connected)
                            .accessibilityLabel("Aplicar perfil \(profile.name)").accessibilityIdentifier("profile-\(profile.name)")
                            .contextMenu {
                                Button("Atualizar com a luz atual") { model.updateProfile(profile) }.disabled(!model.connected)
                                Button("Mudar nome…") { renaming = profile; renameText = profile.name }
                                Button("Eliminar", role: .destructive) { model.deleteProfile(profile) }
                            }
                        }
                    }.padding(.vertical, 3)
                }.frame(height: 36)
            }
            if let error = model.profileError { Text(error).font(.system(size: 11)).foregroundStyle(.orange) }
        }
    }
    private func saveProfile() {
        if model.saveProfile(name: profileName) { profileName = ""; creating = false }
    }
}

private struct PanelSizeKey: PreferenceKey { static var defaultValue: CGSize = .zero; static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() } }
