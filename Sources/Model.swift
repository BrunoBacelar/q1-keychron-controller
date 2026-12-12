import SwiftUI
import Combine
import ServiceManagement

struct Profile: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var lighting: Lighting
}
@MainActor final class LightingModel: ObservableObject {
    @Published var lighting = Lighting()
    @Published var connected = false
    @Published var telemetryDelayed = false
    @Published var panelVisible = false
    @Published var battery: BatteryReading = .unknown
    @Published var transport = "USB"
    @Published var bluetoothAuthorized = false
    @Published var bluetoothFirmwareReady = false
    @Published var bluetoothActive = false
    @Published var checkingPermission = false
    @Published var permissionRequired = false
    @Published var preferredConnection: ConnectionChoice = .usb
    @Published var autoReconnectEnabled = true
    @Published var connecting = false
    @Published var automationSuspended = false
    @Published var batteryAlertsEnabled = true
    @Published var notificationAuthorized = false
    @Published var notificationMessage: String?
    @Published var testNotificationDelivered = false
    @Published var schedule = DailyProfileSchedule()
    @Published var scheduleMessage: String?
    @Published var lastAutomaticProfile: String?
    @Published var lastConnectionAt: Date?
    @Published var lastWakeAt: Date?
    @Published var alertCycle = BatteryAlertCycle()
    @Published var osMode: Int?
    @Published var osBusy = false
    @Published var busy = false
    @Published var message = "A procurar o teclado…"
    @Published var profiles: [Profile] = []
    @Published var profileError: String?
    @Published var launchEnabled = false
    @Published var launchMessage: String?
    private let permissionWorker: @Sendable (WorkerRequest,TimeInterval) async throws -> WorkerReply
    private let usb: any LightingDevice
    private let notifier: any BatteryNotifying
    private let clock: @Sendable () -> Date
    private var automationStarted = false
    private var sleeping = false
    private var connectionRevision = 0
    private var reconnectBackoff = ReconnectionBackoff()
    private var nativeRecovery = NativeRecoveryBackoff()
    private var scheduledRetryAfter = Date.distantPast
    private var launchStatusTask: Task<Void, Never>?
    private var launchStatusCheckedAt = Date.distantPast
    private var connectionTask: Task<Void, Never>?
    private var alertTask: Task<Void, Never>?
    private var lastHandledOccurrence: String?
    private var lastProcessedBattery: BatteryReading?
    private var osGeneration = 0
    private var osTask: Task<Void, Never>?
    private let defaults: UserDefaults
    private var lastEffect = 1
    private var generation = 0
    private var dirty = false
    private var reading = false
    private var communicationFailed = false
    private var lastBatteryRequestAt = Date.distantPast
    private var timer: AnyCancellable?
    private var applying: Task<Void, Never>?
    private var saving: Task<Void, Never>?
    static let profileKey = "lightingProfiles.v1"
    init(defaults: UserDefaults = .standard, startPolling: Bool = true, device: any LightingDevice = KeyboardConnection(), notifier: any BatteryNotifying = SystemBatteryNotifications(), clock: @escaping @Sendable () -> Date = { Date() }, permissionWorker: @escaping @Sendable (WorkerRequest,TimeInterval) async throws -> WorkerReply = {request,timeout in try await WorkerProcess.call(request,timeout:timeout)}) {
        self.notifier = notifier
        self.clock = clock
        self.permissionWorker=permissionWorker
        self.defaults = defaults
        self.usb = device
        self.bluetoothFirmwareReady = defaults.bool(forKey:"bluetoothFirmwareReady")
        lastEffect = max(1, min(22, defaults.integer(forKey: "lastEffect")))
        if let data = defaults.data(forKey: Self.profileKey) {
            do { profiles = try JSONDecoder().decode([Profile].self, from: data); guard profiles.allSatisfy({ $0.lighting.valid && !$0.name.isEmpty }) else { throw KeyboardError.invalid } }
            catch { profileError = "Não foi possível ler os perfis guardados. Os dados originais foram conservados."; profiles = [] }
        } else {
            profiles = [Profile(name: "Foco", lighting: Lighting(effect: 1, brightness: 150, speed: 127, hue: 26, saturation: 80)),
                        Profile(name: "Aurora", lighting: Lighting(effect: 5, brightness: 200, speed: 100, hue: 150, saturation: 220)),
                        Profile(name: "Noite", lighting: Lighting(effect: 1, brightness: 35, speed: 70, hue: 170, saturation: 160))]
        }
        preferredConnection = ConnectionChoice(rawValue: defaults.string(forKey: "preferredConnection.v1") ?? "usb") ?? .usb
        autoReconnectEnabled = defaults.object(forKey: "autoReconnect.v1") as? Bool ?? true
        batteryAlertsEnabled = defaults.object(forKey: "batteryAlerts.v1") as? Bool ?? true
        if let data = defaults.data(forKey: "batteryAlertCycle.v1"), let value = try? JSONDecoder().decode(BatteryAlertCycle.self, from: data) { alertCycle = value }
        if let data = defaults.data(forKey: "dailySchedule.v1"), let value = try? JSONDecoder().decode(DailyProfileSchedule.self, from: data), value.valid {
            schedule = value
        } else {
            schedule = DailyProfileSchedule(dayProfileID: profiles.first { $0.name == "Foco" }?.id, nightProfileID: profiles.first { $0.name == "Noite" }?.id)
            if schedule.valid, let data = try? JSONEncoder().encode(schedule) { defaults.set(data, forKey: "dailySchedule.v1") }
        }
        lastHandledOccurrence = defaults.string(forKey: "manualScheduleOverride.v1")
        refreshLaunchStatus()
        if startPolling {
            if preferredConnection == .usb { refresh() }
            timer = Timer.publish(every: 2.5, on: .main, in: .common).autoconnect().sink { [weak self] _ in self?.poll() }
        }
    }
    func startAutomations() {
        guard !automationStarted else { return }
        automationStarted = true
        if batteryAlertsEnabled { configureNotifications() }
        if autoReconnectEnabled { attemptConnection() }
    }
    func poll(now: Date = Date(), displayAwake: Bool = CGDisplayIsAsleep(CGMainDisplayID()) == 0,
              keyboardIdle: Bool = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) >= 2) {
        guard displayAwake, !sleeping else { return }
        if automationStarted && !connected {
            if automationSuspended && now >= nativeRecovery.nextAttempt { automationSuspended = false }
            if autoReconnectEnabled && !automationSuspended && keyboardIdle { attemptConnection(now: now) }
            return
        }
        guard !communicationFailed else { return }
        if automationStarted && keyboardIdle { evaluateSchedule(now: now) }
        let liveBattery = connected && bluetoothActive && transport == "Bluetooth"
            && now.timeIntervalSince(lastBatteryRequestAt) >= (telemetryDelayed ? 15 : 60)
        if telemetryDelayed && !liveBattery { return }
        if liveBattery && (busy || osBusy || !keyboardIdle) { return }
        refresh(force: liveBattery)
    }
    var connectionControlsBusy: Bool { busy || osBusy || connecting || dirty || reading }
    var status: String {
        if connecting { return "A ligar ao teclado…" }
        if connected && telemetryDelayed && !busy { return "Bluetooth · leitura pendente" }
        return connected ? (busy ? "A aplicar…" : dirty ? "A guardar…" : "Ligado por \(transport)") : permissionRequired ? "Bluetooth por autorizar" : "Sem ligação ao teclado"
    }
    func setAutoReconnect(_ enabled: Bool) {
        autoReconnectEnabled = enabled; defaults.set(enabled, forKey: "autoReconnect.v1")
        if enabled { automationSuspended = false; reconnectBackoff.reset(); nativeRecovery.reset(); attemptConnection() }
    }
    func activateBluetooth() { selectConnection(.bluetooth) }
    func deactivateBluetooth() { selectConnection(.usb) }
    func selectConnection(_ choice: ConnectionChoice) {
        guard !connectionControlsBusy else { return }
        preferredConnection = choice; defaults.set(choice.rawValue, forKey: "preferredConnection.v1")
        connectionRevision += 1; connected = false; automationSuspended = false
        reconnectBackoff.reset(); nativeRecovery.reset(); attemptConnection(manual: true)
    }
    private func attemptConnection(manual: Bool = false, now: Date? = nil) {
        let now = now ?? clock()
        guard !sleeping, !connectionControlsBusy, manual || (autoReconnectEnabled && !automationSuspended && now >= reconnectBackoff.nextAttempt) else { return }
        let choice = preferredConnection, revision = connectionRevision
        connecting = true
        connectionTask = Task {
            defer { connecting = false; if connected && automationStarted { evaluateSchedule(now: clock()) } }
            do {
                if choice == .bluetooth {
                    guard bluetoothFirmwareReady else { throw KeyboardError.unsupported }
                    bluetoothAuthorized = (try await permissionWorker(WorkerRequest(operation: "permission"), 1.5)).permission ?? false
                    guard bluetoothAuthorized else { throw KeyboardError.bluetoothPermission }
                    // The snapshot worker opens and validates the device once.
                    // A separate probe used to open/close it again unnecessarily.
                    guard revision == connectionRevision, !sleeping else { return }
                    await BluetoothGate.shared.enable(); bluetoothActive = true
                } else {
                    await BluetoothGate.shared.disable(); bluetoothActive = false
                }
                guard revision == connectionRevision, !sleeping else { return }
                let read = try await usb.snapshot(force: true)
                guard revision == connectionRevision, !sleeping else { return }
                accept(read, live: true)
                reconnectBackoff.reset(); nativeRecovery.reset(); lastConnectionAt = clock()
                Diagnostics.record("connection.ready", detail: choice.rawValue)
            } catch {
                guard revision == connectionRevision else { return }
                await connectionFailed(error, reconnect: true)
            }
        }
    }
    func systemWillSleep() { sleeping = true; connectionRevision += 1 }
    func systemDidWake(now: Date? = nil) {
        let now = now ?? clock()
        if !sleeping, let lastWakeAt, now.timeIntervalSince(lastWakeAt) < 3 { return }
        sleeping = false; lastWakeAt = now; connected = false; connectionRevision += 1
        reconnectBackoff.reset()
        if autoReconnectEnabled && !automationSuspended { attemptConnection(now: now) }
    }
    private func connectionFailed(_ error: Error, reconnect: Bool) async {
        Diagnostics.record("connection.failed", detail: error.localizedDescription)
        connected = false; communicationFailed = true; message = error.localizedDescription
        permissionRequired = false
        if let failure = error as? KeyboardError {
            switch failure {
            case .bluetoothPermission: permissionRequired = true
            case .workerTimeout, .workerFailure:
                automationSuspended = true; nativeRecovery.failed(at: clock())
            default: break
            }
        }
        if preferredConnection == .bluetooth { await BluetoothGate.shared.disable(); bluetoothActive = false }
        if reconnect { reconnectBackoff.failed(at: clock()) }
    }
    private func accept(_ read: DeviceSnapshot, live: Bool) {
        let recovered = !connected || telemetryDelayed
        communicationFailed = false
        if live || read.transport != "Bluetooth" {
            lastBatteryRequestAt = clock(); nativeRecovery.reset()
            if telemetryDelayed { telemetryDelayed = false }
            if automationSuspended { automationSuspended = false }
        }
        // Cached polls must not rebuild SwiftUI and redraw the status item.
        if lighting != read.lighting { lighting = read.lighting }
        if !connected { connected = true }
        if transport != read.transport { transport = read.transport }
        if battery != read.battery { battery = read.battery }
        if permissionRequired { permissionRequired = false }
        if read.bluetoothControlSupported && !bluetoothFirmwareReady {
            bluetoothFirmwareReady = true; defaults.set(true, forKey: "bluetoothFirmwareReady")
        }
        if recovered { message = "As alterações ficam guardadas no teclado." }
        rememberEffect(read.lighting.effect)
        if !osBusy && osMode != read.mode { osMode = read.mode }
        if automationStarted { processBatteryAlerts() }
    }
    private func delayedReply(_ error: Error) {
        if !telemetryDelayed { telemetryDelayed = true }
        communicationFailed = false
        lastBatteryRequestAt = clock()
        scheduledRetryAfter = clock().addingTimeInterval(30)
        message = "O teclado não confirmou a operação. A ligação mantém-se; vou tentar atualizar novamente."
        Diagnostics.record("connection.replyDelayed", detail: error.localizedDescription)
    }
    var displayedEffect: Int { lighting.effect == 0 ? lastEffect : lighting.effect }
    var color: Color { Color(hue: Double(lighting.hue)/255, saturation: Double(lighting.saturation)/255, brightness: 1) }
    var batteryText: String { guard connected,let percent=battery.percent else{return "—"};return "\(percent)%" }
    var batterySymbol: String {
        guard connected,let percent=battery.percent else{return "battery.0percent"}
        return percent<13 ? "battery.0percent" : percent<38 ? "battery.25percent" : percent<63 ? "battery.50percent" : percent<88 ? "battery.75percent" : "battery.100percent"
    }
    var batteryHelp: String {
        guard let percent=battery.percent else{return "À espera de uma medição real da bateria."}
        let minutes=max(0,Int(Date().timeIntervalSince(battery.measuredAt)/60))
        return "\(percent)%" + (battery.externalPower ? " · Ligado à corrente" : " · A usar bateria") + (minutes>=2 ? " · Leitura de há \(minutes) min" : "")
    }
    func authorizeBluetooth() {
        BluetoothPermission.requestFromUser()
        message="Nas definições, adiciona Q1 Keychron Controller à Monitorização de Entrada para retomar a ligação que escolheste."
    }
    func checkBluetoothPermission() {
        guard !checkingPermission else{return};checkingPermission=true
        Task {
            defer{checkingPermission=false}
            do {bluetoothAuthorized=(try await permissionWorker(WorkerRequest(operation:"permission"),1.5)).permission ?? false}
            catch{bluetoothAuthorized=false}
        }
    }
    func refresh(force: Bool = false) {
        guard !sleeping, !connecting, !dirty, !reading, force || (!communicationFailed && !telemetryDelayed) else { return }
        if force { automationSuspended = false; nativeRecovery.reset() }
        if force, automationStarted, !connected, preferredConnection == .bluetooth, !bluetoothActive {
            attemptConnection(manual: true); return
        }
        reading = true
        let revision = generation
        let osRevision = osGeneration
        let connectionVersion = connectionRevision
        Task {
            defer { reading = false }
            do {
                let read = try await usb.snapshot(force:force)
                guard generation == revision, connectionVersion == connectionRevision, !sleeping, !dirty else { return }
                accept(read, live: force)
                if osRevision == osGeneration && !osBusy && osMode != read.mode { osMode = read.mode }
                if automationStarted { evaluateSchedule(now: clock()) }
            } catch {
                guard generation == revision, connectionVersion == connectionRevision, !sleeping else { return }
                if case KeyboardError.timeout = error, connected, transport == "Bluetooth" { delayedReply(error) }
                else { await connectionFailed(error, reconnect: true) }
            }
        }
    }
    private func rememberEffect(_ effect: Int) {
        if effect > 0 && lastEffect != effect { lastEffect = effect; defaults.set(effect, forKey: "lastEffect") }
    }
    func setOS(_ mode: Int) {
        guard connected, !osBusy, [0,2].contains(mode), mode != osMode else { return }
        osBusy = true; osGeneration += 1
        osTask = Task {
            defer { osBusy = false }
            do { osMode = try await usb.setOS(mode); communicationFailed=false; message = "Modo \(mode == 0 ? "Mac" : "Windows") guardado no teclado." }
            catch {
                if case KeyboardError.timeout = error, connected, transport == "Bluetooth" { delayedReply(error) }
                else { await connectionFailed(error, reconnect: true) }
            }
        }
    }
    func setPower(_ enabled: Bool) { var value = lighting; value.effect = enabled ? lastEffect : 0; edit(value) }
    func setEffect(_ effect: Int) { var value = lighting; value.effect = effect; edit(value) }
    func set(_ path: WritableKeyPath<Lighting, Int>, _ value: Double) {
        var changed = lighting; changed[keyPath: path] = max(0,min(255,Int(value.rounded()))); edit(changed)
    }
    func setColor(_ color: Color) {
        guard let ns = NSColor(color).usingColorSpace(.deviceRGB) else { return }
        var value = lighting; value.hue = Int((ns.hueComponent * 255).rounded()); value.saturation = Int((ns.saturationComponent * 255).rounded()); edit(value)
    }
    func edit(_ value: Lighting) { edit(value, occurrence: nil, profileName: nil) }
    private func edit(_ value: Lighting, occurrence: String?, profileName: String?) {
        guard connected, value.valid else { return }
        if occurrence == nil {
            lastHandledOccurrence = schedule.occurrence(at: clock())?.key
            defaults.set(lastHandledOccurrence, forKey: "manualScheduleOverride.v1")
        }
        lighting = value; rememberEffect(value.effect); generation += 1
        let revision = generation
        dirty = true; busy = true
        applying?.cancel(); saving?.cancel()
        applying = Task {
            do {
                try await Task.sleep(for: .milliseconds(transport == "Bluetooth" ? 350 : 130)); try Task.checkCancellation()
                let actual = try await usb.apply(value, persist: false)
                guard generation == revision else { return }
                lighting = actual; connected = true; busy = false
                saving = Task {
                    do {
                        try await Task.sleep(for: .milliseconds(850)); try Task.checkCancellation()
                        try await usb.save()
                        guard generation == revision else { return }
                        dirty = false; message = "Guardado no teclado."
                        if let occurrence { lastHandledOccurrence = occurrence; defaults.removeObject(forKey: "manualScheduleOverride.v1"); lastAutomaticProfile = profileName; scheduleMessage = "\(profileName ?? "Perfil") aplicado automaticamente." }
                    } catch is CancellationError {} catch { failed(error, revision: revision) }
                }
            } catch is CancellationError {} catch { failed(error, revision: revision) }
        }
    }
    private func failed(_ error: Error, revision: Int) {
        guard generation == revision else { return }
        busy = false; dirty = false
        if case KeyboardError.timeout = error, connected, transport == "Bluetooth" {
            delayedReply(error); return
        }
        communicationFailed = true; connected = false; message = error.localizedDescription
        if let failure = error as? KeyboardError {
            switch failure { case .workerTimeout, .workerFailure: automationSuspended = true; nativeRecovery.failed(at: clock()); default: break }
        }
        reconnectBackoff.failed(at: clock())
    }
    @discardableResult func saveProfile(name: String) -> Bool {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !trimmed.isEmpty else { return false }
        profiles.append(Profile(name: trimmed, lighting: lighting)); return persistProfiles()
    }
    func applyProfile(_ profile: Profile) { edit(profile.lighting) }
    func renameProfile(_ profile: Profile, name: String) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !name.isEmpty, let i = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[i].name = name; _ = persistProfiles()
    }
    func updateProfile(_ profile: Profile) {
        guard let i = profiles.firstIndex(where: { $0.id == profile.id }) else { return }; profiles[i].lighting = lighting; _ = persistProfiles()
    }
    func deleteProfile(_ profile: Profile) { profiles.removeAll { $0.id == profile.id }; _ = persistProfiles() }
    @discardableResult private func persistProfiles() -> Bool {
        do {
            // Keep malformed previous data recoverable before any explicit profile edit.
            if profileError != nil, let old = defaults.data(forKey: Self.profileKey) { defaults.set(old, forKey: "profilesRecovery") }
            let data = try JSONEncoder().encode(profiles); defaults.set(data, forKey: Self.profileKey); profileError = nil; return true
        } catch { profileError = "Não foi possível guardar o perfil: \(error.localizedDescription)"; return false }
    }
    func setBatteryAlerts(_ enabled: Bool) {
        batteryAlertsEnabled = enabled; defaults.set(enabled, forKey: "batteryAlerts.v1")
        if enabled { configureNotifications() }
    }
    func configureNotifications() {
        Task {
            notificationAuthorized = await notifier.authorize()
            notificationMessage = notificationAuthorized ? nil : "Ativa as notificações da Q1 Keychron Controller nas Definições do Sistema."
            if notificationAuthorized { processBatteryAlerts() }
        }
    }
    private func persistAlertCycle() { if let data = try? JSONEncoder().encode(alertCycle) { defaults.set(data, forKey: "batteryAlertCycle.v1") } }
    func processBatteryAlerts() {
        guard connected else { return }
        var observed = alertCycle
        observed.observe(battery, now: clock())
        if observed != alertCycle { alertCycle = observed; persistAlertCycle() }
        guard batteryAlertsEnabled, notificationAuthorized, alertTask == nil,
              let threshold = alertCycle.pending(battery, now: clock()), let percent = battery.percent else { return }
        alertTask = Task {
            defer { alertTask = nil }
            do {
                try await notifier.deliver(threshold: threshold, percent: percent)
                alertCycle.markSent(threshold); persistAlertCycle()
            } catch { notificationMessage = "Não foi possível apresentar o aviso de bateria." }
        }
    }
    func testBatteryNotification() {
        Task {
            notificationAuthorized = await notifier.authorize()
            guard notificationAuthorized else { notificationMessage = "Autoriza as notificações nas Definições do Sistema."; return }
            do {
                testNotificationDelivered = try await notifier.test()
                notificationMessage = testNotificationDelivered ? "Aviso de teste apresentado." : "Aviso enviado. Confirma as definições de notificações e de Concentração."
            } catch { notificationMessage = "Não foi possível enviar o aviso de teste." }
        }
    }
    @discardableResult func saveSchedule(_ value: DailyProfileSchedule) -> Bool {
        guard value.valid, profiles.contains(where: { $0.id == value.dayProfileID }), profiles.contains(where: { $0.id == value.nightProfileID }) else {
            scheduleMessage = "Escolhe dois horários diferentes e os respetivos perfis."; return false
        }
        schedule = value
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: "dailySchedule.v1") }
        lastHandledOccurrence = nil; defaults.removeObject(forKey: "manualScheduleOverride.v1"); scheduleMessage = value.enabled ? "Horários guardados." : "Horários desligados."
        evaluateSchedule(now: clock()); return true
    }
    func evaluateSchedule(now: Date, calendar: Calendar = .current) {
        guard connected, !sleeping, !telemetryDelayed, now >= scheduledRetryAfter, !connectionControlsBusy, let occurrence = schedule.occurrence(at: now, calendar: calendar), occurrence.key != lastHandledOccurrence else { return }
        guard let profile = profiles.first(where: { $0.id == occurrence.profileID }) else { scheduleMessage = "Escolhe novamente o perfil que foi removido."; return }
        if profile.lighting == lighting {
            lastHandledOccurrence = occurrence.key; defaults.removeObject(forKey: "manualScheduleOverride.v1"); lastAutomaticProfile = profile.name; scheduleMessage = "\(profile.name) ativo neste horário."; return
        }
        edit(profile.lighting, occurrence: occurrence.key, profileName: profile.name)
    }
    func runtimeStatus() -> [String: Any] {
        ["version": "1.3.2", "connected": connected, "transport": transport, "preferredConnection": preferredConnection.rawValue,
         "telemetryDelayed": telemetryDelayed, "nativeRecoveryAt": nativeRecovery.nextAttempt.timeIntervalSince1970, "autoReconnect": autoReconnectEnabled, "connecting": connecting, "automationSuspended": automationSuspended,
         "battery": battery.percent as Any? ?? NSNull(), "notificationAuthorized": notificationAuthorized,
         "batteryAlerts": batteryAlertsEnabled, "sent20": alertCycle.sent20, "sent10": alertCycle.sent10,
         "testNotificationDelivered": testNotificationDelivered, "scheduleEnabled": schedule.enabled,
         "dayMinute": schedule.dayMinute, "nightMinute": schedule.nightMinute,
         "lastAutomaticProfile": lastAutomaticProfile as Any? ?? NSNull(),
         "lastConnectionAt": lastConnectionAt?.timeIntervalSince1970 as Any? ?? NSNull(),
         "lastWakeAt": lastWakeAt?.timeIntervalSince1970 as Any? ?? NSNull(),
         "lighting": ["effect": lighting.effect, "brightness": lighting.brightness, "speed": lighting.speed, "hue": lighting.hue, "saturation": lighting.saturation],
         "message": message, "scheduleMessage": scheduleMessage as Any? ?? NSNull()]
    }
    func refreshLaunchStatus() {
        guard launchStatusTask == nil, clock().timeIntervalSince(launchStatusCheckedAt) >= 60 else { return }
        launchStatusCheckedAt = clock()
        launchStatusTask = Task {
            defer { launchStatusTask = nil }
            let status = await LoginService.status()
            if launchEnabled != status.enabled { launchEnabled = status.enabled }
            let text = status.requiresApproval ? "Autoriza a app nos Itens de início de sessão." : nil
            if launchMessage != text { launchMessage = text }
        }
    }
    func setLaunch(_ enabled: Bool) {
        Task {
            do {
                let status = try await LoginService.setEnabled(enabled)
                launchEnabled = status.enabled
                launchMessage = status.requiresApproval ? "Autoriza a app nos Itens de início de sessão." : nil
            } catch { launchMessage = "Não foi possível alterar o início automático: \(error.localizedDescription)" }
        }
    }
    func quit() {
        applying?.cancel(); saving?.cancel()
        Task {
            await osTask?.value
            guard connected, dirty else { NSApp.terminate(nil); return }
            do { _ = try await usb.apply(lighting, persist: true); NSApp.terminate(nil) }
            catch { dirty = false; busy = false; message = "Não foi possível guardar antes de sair. \(error.localizedDescription)"; connected = false }
        }
    }
}
