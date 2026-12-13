import CoreBluetooth
import AVFoundation

final class HeartRateMonitor: NSObject, ObservableObject {
    @Published var bpm: Int?
    @Published var status = "Wear the belt, then tap Start run"
    @Published var running = false

    private let service = CBUUID(string: "180D")
    private let measurement = CBUUID(string: "2A37")
    private var central: CBCentralManager!
    private var belt: CBPeripheral?
    private let voice = AVSpeechSynthesizer()

    private enum Zone { case below, inside, above }
    private var announced = Zone.inside
    private var outsideSince: Date?
    private var lastAlert = Date.distantPast
    private let delay: TimeInterval = 7      // seconds outside before the first alert
    private let repeatEvery: TimeInterval = 30

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
        voice.delegate = self
    }

    func start() {
        running = true
        announced = .inside
        outsideSince = nil
        say("Run started")
        scan()
    }

    func stop() {
        running = false
        central.stopScan()
        if let belt { central.cancelPeripheralConnection(belt) }
        belt = nil
        bpm = nil
        status = "Stopped"
    }

    private func scan() {
        guard running else { return }
        guard central.state == .poweredOn else {
            status = "Turn on Bluetooth and allow access"
            return
        }
        status = "Searching for your belt..."
        // The belt may already be connected to the iPhone by another app.
        if let known = central.retrieveConnectedPeripherals(withServices: [service]).first {
            connect(known)
        } else {
            central.scanForPeripherals(withServices: [service])
        }
    }

    private func connect(_ peripheral: CBPeripheral) {
        central.stopScan()
        belt = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    private func check(_ value: Int) {
        let defaults = UserDefaults.standard
        let low = defaults.object(forKey: "low") as? Int ?? 135
        let high = defaults.object(forKey: "high") as? Int ?? 150
        let zone: Zone = value > high ? .above : value < low ? .below : .inside
        let now = Date()

        if zone == .inside {
            outsideSince = nil
            if announced != .inside {
                announced = .inside
                say("Back in zone, \(value)")
            }
            return
        }
        let since = outsideSince ?? now
        outsideSince = since
        guard now.timeIntervalSince(since) >= delay else { return }
        if zone != announced || now.timeIntervalSince(lastAlert) >= repeatEvery {
            announced = zone
            lastAlert = now
            say(zone == .above ? "\(value), slow down" : "\(value), speed up")
        }
    }

    private func say(_ text: String) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
        try? session.setActive(true)
        voice.speak(AVSpeechUtterance(string: text))
    }
}

extension HeartRateMonitor: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        // Restore music volume once we have finished talking.
        if !synthesizer.isSpeaking {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

extension HeartRateMonitor: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        scan()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        status = "Connected to \(peripheral.name ?? "heart rate belt")"
        peripheral.discoverServices([service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if running { central.connect(peripheral) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard running else { return }
        bpm = nil
        outsideSince = nil
        status = "Signal lost, reconnecting..."
        say("Heart rate signal lost")
        central.connect(peripheral)   // stays pending until the belt returns
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for found in peripheral.services ?? [] {
            peripheral.discoverCharacteristics([measurement], for: found)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for item in service.characteristics ?? [] where item.uuid == measurement {
            peripheral.setNotifyValue(true, for: item)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard running, let data = characteristic.value, data.count >= 2 else { return }
        let bytes = [UInt8](data)
        // Bit 0 of the flags byte says whether the value is 8 or 16 bit.
        let wide = bytes[0] & 0x01 != 0
        guard !wide || bytes.count >= 3 else { return }
        let value = wide ? Int(bytes[1]) | Int(bytes[2]) << 8 : Int(bytes[1])
        guard value > 0 else { return }
        bpm = value
        check(value)
    }
}
