import Foundation
import AppKit

// The UI does not call IOKit, request HID access or open a Bluetooth device.
// Granting permission never arms Bluetooth. Hardware access is explicit and
// confined to a deadline-limited child process.
enum BluetoothPermission {
    static var granted:Bool {false} // No synchronous permission query on the UI.
    @MainActor static func requestFromUser() {
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }
}
actor BluetoothGate {
    static let shared=BluetoothGate()
    private var armed=false
    private var latest:DeviceSnapshot?
    func enable(){armed=true;latest=nil}
    func disable(){armed=false;latest=nil}
    var enabled:Bool {armed}
    func store(_ value:DeviceSnapshot){latest=value}
    func cached()->DeviceSnapshot?{latest}
}
