import Foundation
import IOKit.hid
import Darwin

// This file runs only in --hid-worker, before NSApplication is created.
// A second, independent watchdog ends the worker even if the UI disappears.
private enum WorkerPermission {
    typealias Check = @convention(c) (Int32)->Int32
    static var granted:Bool {
        guard let h=dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_LAZY),let p=dlsym(h,"IOHIDCheckAccess") else{return false}
        return unsafeBitCast(p,to:Check.self)(1)==0
    }
}
private final class BluetoothWorkerSession {
    private let manager=IOHIDManagerCreate(kCFAllocatorDefault,0)
    private let device:IOHIDDevice
    private let owner=ReportStorage()
    private let runLoop:CFRunLoop=CFRunLoopGetCurrent()
    private var opened=false
    private var elements:[IOHIDElement]=[]
    private var decoder=ConsumerDecoder()
    private var response:DeviceSnapshot?
    private var expectedSequence:UInt8=0
    init() throws {
        guard WorkerPermission.granted else{throw KeyboardError.bluetoothPermission}
        let match:[String:Any]=[kIOHIDVendorIDKey:0x3434,kIOHIDProductIDKey:0x0611,kIOHIDTransportKey:"Bluetooth",kIOHIDPrimaryUsagePageKey:1,kIOHIDPrimaryUsageKey:6]
        IOHIDManagerSetDeviceMatching(manager,match as CFDictionary)
        guard let candidate=(IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>)?.first else{throw KeyboardError.disconnected}
        device=candidate
        let result=IOHIDDeviceOpen(candidate,0)
        guard result==kIOReturnSuccess else{throw KeyboardError.access(result)}
        opened=true
        let all=(IOHIDDeviceCopyMatchingElements(candidate,nil,0) as? [IOHIDElement]) ?? []
        elements=[UInt32(3),4,5].compactMap {usage in all.first {IOHIDElementGetType($0)==kIOHIDElementTypeOutput && IOHIDElementGetUsagePage($0)==8 && IOHIDElementGetUsage($0)==usage}}
        guard elements.count==3 else{throw KeyboardError.unsupported}
        IOHIDDeviceRegisterInputReportCallback(candidate,owner.bytes,64,{context,result,_,_,id,bytes,count in
            guard let context,result==kIOReturnSuccess,count>0 else{return}
            guard let usage=ConsumerReport.usage(reportID:id,bytes:Array(UnsafeBufferPointer(start:bytes,count:count))) else{return}
            let session=Unmanaged<BluetoothWorkerSession>.fromOpaque(context).takeUnretainedValue()
            if let packet=session.decoder.consume(usage),let value=try? GlassWire.snapshot(packet,transport:"Bluetooth"),value.sequence==session.expectedSequence {session.response=value}
        },Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(candidate,runLoop,CFRunLoopMode.defaultMode.rawValue)
    }
    deinit {
        if opened {
            IOHIDDeviceUnscheduleFromRunLoop(device,runLoop,CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceRegisterInputReportCallback(device,owner.bytes,64,nil,nil)
            IOHIDDeviceClose(device,0)
        }
    }
    private func wait(_ seconds:TimeInterval){let limit=Date().addingTimeInterval(seconds);while Date()<limit{CFRunLoopRunInMode(.defaultMode,min(0.01,limit.timeIntervalSinceNow),true)}}
    private func field(_ bits:UInt8) throws {
        for i in 0..<3 {
            let value=IOHIDValueCreateWithIntegerValue(kCFAllocatorDefault,elements[i],0,Int((bits>>i)&1))
            let result=IOHIDDeviceSetValue(device,elements[i],value)
            guard result==kIOReturnSuccess else{throw KeyboardError.access(result)}
        }
    }
    func probe() -> Bool {elements.count==3} // No output writes during connect.
    func exchange(op:UInt8,payload:[UInt8]=[]) throws -> DeviceSnapshot {
        expectedSequence=UInt8.random(in:1...255);response=nil
        let command=try GlassWire.command(sequence:expectedSequence,op:op,payload:payload)
        try field(7);wait(0.25);try field(0);wait(0.07)
        var clock:UInt8=0
        for byte in command {for shift in stride(from:0,to:8,by:2){clock ^= 1;try field(((byte>>shift)&3)|(clock<<2));wait(0.035)}}
        try field(0)
        let limit=Date().addingTimeInterval(2.5)
        while response==nil && Date()<limit{CFRunLoopRunInMode(.defaultMode,0.02,true)}
        guard let response else{throw KeyboardError.timeout};return response
    }
}
enum HIDWorkerMain {
    static func run()->Int32 {
        // Never keep a child with an outstanding driver call indefinitely.
        let pid=getpid()
        DispatchQueue.global(qos:.userInitiated).asyncAfter(deadline:.now()+6.5){kill(pid,SIGKILL)}
        do {
            let data=FileHandle.standardInput.readDataToEndOfFile()
            let request=try JSONDecoder().decode(WorkerRequest.self,from:data)
            let reply:WorkerReply
            if request.operation=="permission" {
                reply=WorkerReply(ok:true,permission:WorkerPermission.granted)
            } else if request.operation.hasPrefix("bt-") {
                let bt=try BluetoothWorkerSession()
                if request.operation=="bt-probe" {reply=WorkerReply(ok:bt.probe())}
                else {
                    let snapshot:DeviceSnapshot
                    switch request.operation {
                    case "bt-snapshot":snapshot=try bt.exchange(op:0)
                    case "bt-apply":
                        guard let v=request.lighting,v.valid else{throw KeyboardError.invalid}
                        snapshot=try bt.exchange(op:1,payload:[UInt8(v.effect),UInt8(v.brightness),UInt8(v.speed),UInt8(v.hue),UInt8(v.saturation)])
                    case "bt-mode":guard let mode=request.mode,[0,2].contains(mode) else{throw KeyboardError.invalid};snapshot=try bt.exchange(op:2,payload:[UInt8(mode)])
                    case "bt-save":snapshot=try bt.exchange(op:3)
                    default:throw KeyboardError.invalid
                    }
                    reply=WorkerReply(ok:true,snapshot:snapshot)
                }
            } else {
                let usb=try HIDSession();try usb.checkProtocol()
                switch request.operation {
                case "usb-snapshot":
                    let value:DeviceSnapshot
                    do{value=try usb.snapshot()}catch KeyboardError.unsupported{value=DeviceSnapshot(lighting:try usb.read(),mode:try usb.readOS(),battery:.unknown,transport:"USB")}
                    reply=WorkerReply(ok:true,snapshot:value)
                case "usb-apply":guard let v=request.lighting,v.valid else{throw KeyboardError.invalid};let light=try usb.apply(v,persist:request.persist);reply=WorkerReply(ok:true,snapshot:DeviceSnapshot(lighting:light,mode:try usb.readOS(),battery:.unknown,transport:"USB"))
                case "usb-mode":guard let mode=request.mode else{throw KeyboardError.invalid};let modeValue=try usb.setOS(mode);reply=WorkerReply(ok:true,snapshot:DeviceSnapshot(lighting:try usb.read(),mode:modeValue,battery:.unknown,transport:"USB"))
                case "usb-save":_=try usb.request([9,3]);reply=WorkerReply(ok:true)
                default:throw KeyboardError.invalid
                }
            }
            let encoded=try JSONEncoder().encode(reply);FileHandle.standardOutput.write(encoded);return 0
        }catch{
            let code:String
            switch error {
            case KeyboardError.bluetoothPermission:code="permission"
            case KeyboardError.disconnected:code="disconnected"
            case KeyboardError.unsupported:code="unsupported"
            case KeyboardError.timeout:code="timeout"
            case KeyboardError.access:code="access"
            default:code="failure"
            }
            if let encoded=try? JSONEncoder().encode(WorkerReply(ok:false,error:code,message:error.localizedDescription)){FileHandle.standardOutput.write(encoded)}
            return 0
        }
    }
}
