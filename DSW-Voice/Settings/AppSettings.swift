import Foundation
import Combine
import SwiftUI
import AudioToolbox

enum NoiseSuppressionMode: String, CaseIterable {
    case normal = "normal"
    case rnnoise = "rnnoise"
    case voiceIsolation = "voiceIsolation"
    
    var displayName: String {
        switch self {
        case .normal:
            return "Normal (Lightweight)"
        case .rnnoise:
            return "RNNoise (Medium)"
        case .voiceIsolation:
            return "Voice Isolation (macOS)"
        }
    }
    
    var description: String {
        switch self {
        case .normal:
            return "CPU: 5-10% | Fast spectral subtraction"
        case .rnnoise:
            return "CPU: 15-25% | Deep learning noise reduction"
        case .voiceIsolation:
            return "CPU: 10-15% | Apple's native voice isolation"
        }
    }
}

class AppSettings: ObservableObject {
    static let shared = AppSettings()
    
    // MARK: - Published Properties
    @Published var noiseReductionIntensity: Double = 0.7 {
        didSet {
            userDefaults.set(noiseReductionIntensity, forKey: intensityKey)
            NoiseReductionEngine.shared.intensity = noiseReductionIntensity
            SoundManager.shared.playFeedback()
        }
    }
    
    @Published var selectedInputDeviceID: AudioDeviceID? = nil {
        didSet {
            userDefaults.set(selectedInputDeviceID.map(Int.init) ?? 0, forKey: deviceIDKey)
            SoundManager.shared.playFeedback()
            NotificationCenter.default.post(name: .inputDeviceChanged, object: selectedInputDeviceID)
        }
    }
    
    @Published var enableBypass: Bool = false {
        didSet {
            userDefaults.set(enableBypass, forKey: bypassKey)
            SoundManager.shared.playFeedback()
        }
    }
    
    @Published var availableDevices: [AudioDeviceItem] = []
    @Published var availableOutputDevices: [AudioDeviceItem] = []
    @Published var selectedOutputDeviceID: AudioDeviceID? = nil {
        didSet {
            userDefaults.set(selectedOutputDeviceID.map(Int.init) ?? 0, forKey: outputDeviceIDKey)
            SoundManager.shared.playFeedback()
            NotificationCenter.default.post(name: .outputDeviceChanged, object: selectedOutputDeviceID)
        }
    }
    
    @Published var noiseSuppressionMode: NoiseSuppressionMode = .normal {
        didSet {
            userDefaults.set(noiseSuppressionMode.rawValue, forKey: modeKey)
            SoundManager.shared.playFeedback()
            NotificationCenter.default.post(name: .noiseSuppressionModeChanged, object: noiseSuppressionMode)
        }
    }
    
    @Published var lastError: String?
    
    // MARK: - Private Properties
    private let userDefaults = UserDefaults.standard
    private var deviceMonitor: Any?
    
    // MARK: - UserDefaults Keys
    private let intensityKey = "noiseReductionIntensity"
    private let deviceIDKey = "selectedInputDeviceID"
    private let outputDeviceIDKey = "selectedOutputDeviceID"
    private let bypassKey = "enableBypass"
    private let modeKey = "noiseSuppressionMode"
    
    private init() {
        noiseReductionIntensity = userDefaults.double(forKey: intensityKey)
        if noiseReductionIntensity == 0 {
            noiseReductionIntensity = 0.7
        }
        
        let deviceID = userDefaults.integer(forKey: deviceIDKey)
        selectedInputDeviceID = deviceID > 0 ? AudioDeviceID(deviceID) : nil
        
        let outputDeviceID = userDefaults.integer(forKey: outputDeviceIDKey)
        selectedOutputDeviceID = outputDeviceID > 0 ? AudioDeviceID(outputDeviceID) : nil
        
        enableBypass = userDefaults.bool(forKey: bypassKey)
        
        // Load noise suppression mode
        if let modeString = userDefaults.string(forKey: modeKey),
           let mode = NoiseSuppressionMode(rawValue: modeString) {
            noiseSuppressionMode = mode
        } else {
            // Default to normal mode
            noiseSuppressionMode = .normal
        }
        
        NoiseReductionEngine.shared.intensity = noiseReductionIntensity
        NoiseReductionEngine.shared.mode = noiseSuppressionMode
        
        // Load devices initially
        refreshDevices()
        refreshOutputDevices()
        
        // Start monitoring for device changes
        AudioDeviceMonitor.shared.startMonitoring { [weak self] in
            self?.refreshDevices()
            self?.refreshOutputDevices()
        }
    }
    
    // MARK: - Public Methods
    
    func resetToDefaults() {
        noiseReductionIntensity = 0.7
        enableBypass = false
    }
    
    func refreshDevices() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let devices = self?.queryAudioDevices() ?? []
            
            // Ensure UI updates happen on main thread
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.availableDevices = devices
                
                // Auto-select first device if none selected
                if self.selectedInputDeviceID == nil && !devices.isEmpty {
                    self.selectedInputDeviceID = devices.first?.id
                }
                
                // If selected device is no longer available, select first available
                if let selectedID = self.selectedInputDeviceID,
                   !devices.contains(where: { $0.id == selectedID }) {
                    self.selectedInputDeviceID = devices.first?.id
                }
            }
        }
    }
    
    func refreshOutputDevices() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let devices = self?.queryOutputAudioDevices() ?? []
            
            // Ensure UI updates happen on main thread
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.availableOutputDevices = devices
                
                // Auto-select first device if none selected
                if self.selectedOutputDeviceID == nil && !devices.isEmpty {
                    self.selectedOutputDeviceID = devices.first?.id
                }
                
                // If selected device is no longer available, select first available
                if let selectedID = self.selectedOutputDeviceID,
                   !devices.contains(where: { $0.id == selectedID }) {
                    self.selectedOutputDeviceID = devices.first?.id
                }
            }
        }
    }
    
    func getDefaultInputDevice() -> AudioDeviceID? {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var deviceID: AudioDeviceID = 0
        var dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize,
            &deviceID
        )
        
        return status == noErr ? deviceID : nil
    }
    
    // MARK: - Private Methods
    
    private func queryAudioDevices() -> [AudioDeviceItem] {
        var devices: [AudioDeviceItem] = []
        
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize
        )
        
        guard status == noErr else {
            lastError = "Failed to get device list size: \(status)"
            return []
        }
        
        let deviceCount = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
        
        status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize,
            &deviceIDs
        )
        
        guard status == noErr else {
            lastError = "Failed to get device list: \(status)"
            return []
        }
        
        for deviceID in deviceIDs {
            if let device = getDeviceInfo(deviceID) {
                devices.append(device)
            }
        }
        
        return devices.sorted { $0.name < $1.name }
    }
    
    private func queryOutputAudioDevices() -> [AudioDeviceItem] {
        var devices: [AudioDeviceItem] = []
        
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize
        )
        
        guard status == noErr else {
            lastError = "Failed to get output device list size: \(status)"
            return []
        }
        
        let deviceCount = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
        
        status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize,
            &deviceIDs
        )
        
        guard status == noErr else {
            lastError = "Failed to get output device list: \(status)"
            return []
        }
        
        for deviceID in deviceIDs {
            if let device = getOutputDeviceInfo(deviceID) {
                devices.append(device)
            }
        }
        
        return devices.sorted { $0.name < $1.name }
    }
    
    private func getDeviceInfo(_ deviceID: AudioDeviceID) -> AudioDeviceItem? {
        // Check if this is an input device
        var inputPropertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var inputDataSize: UInt32 = 0
        let inputStatus = AudioObjectGetPropertyDataSize(
            deviceID,
            &inputPropertyAddress,
            0,
            nil,
            &inputDataSize
        )
        
        guard inputStatus == noErr && inputDataSize > 0 else {
            return nil
        }
        
        // Get device name - try CFString property first, fallback to C string
        var namePropertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        // Check if CFString property exists
        if AudioObjectHasProperty(deviceID, &namePropertyAddress) {
            // CFStringRef is a pointer, allocate space for the pointer value
            var nameDataSize: UInt32 = UInt32(MemoryLayout<CFString>.size)
            
            // Buffer to hold the CFStringRef pointer
            let namePtr = UnsafeMutablePointer<CFString?>.allocate(capacity: 1)
            defer {
                namePtr.deallocate()
            }
            namePtr.pointee = nil
            
            let nameStatus = AudioObjectGetPropertyData(
                deviceID,
                &namePropertyAddress,
                0,
                nil,
                &nameDataSize,
                namePtr
            )
            
            if nameStatus == noErr, let cfString = namePtr.pointee {
                // Convert CFString to Swift String (toll-free bridged)
                let deviceName = cfString as String
                return AudioDeviceItem(id: deviceID, name: deviceName)
            }
        }
        
        // Fallback: Use C string property (kAudioDevicePropertyDeviceName)
        var cStringPropertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var cStringDataSize: UInt32 = 0
        var cStringStatus = AudioObjectGetPropertyDataSize(
            deviceID,
            &cStringPropertyAddress,
            0,
            nil,
            &cStringDataSize
        )
        
        guard cStringStatus == noErr && cStringDataSize > 0 else {
            return getDeviceNameFallback(deviceID)
        }
        
        // Allocate buffer for C string
        let cStringBuffer = UnsafeMutablePointer<CChar>.allocate(capacity: Int(cStringDataSize))
        defer {
            cStringBuffer.deallocate()
        }
        
        cStringStatus = AudioObjectGetPropertyData(
            deviceID,
            &cStringPropertyAddress,
            0,
            nil,
            &cStringDataSize,
            cStringBuffer
        )
        
        guard cStringStatus == noErr else {
            return getDeviceNameFallback(deviceID)
        }
        
        // Convert C string to Swift String
        let deviceName = String(cString: cStringBuffer)
        return AudioDeviceItem(id: deviceID, name: deviceName)
    }
    
    private func getDeviceNameFallback(_ deviceID: AudioDeviceID) -> AudioDeviceItem? {
        // Fallback: Get device UID and use it as name
        var uidPropertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var uidDataSize: UInt32 = UInt32(MemoryLayout<CFString>.size)
        let uidPtr = UnsafeMutablePointer<CFString?>.allocate(capacity: 1)
        defer {
            uidPtr.deallocate()
        }
        uidPtr.pointee = nil
        
        let uidStatus = AudioObjectGetPropertyData(
            deviceID,
            &uidPropertyAddress,
            0,
            nil,
            &uidDataSize,
            uidPtr
        )
        
        if uidStatus == noErr, let cfUID = uidPtr.pointee {
            let deviceUID = cfUID as String
            return AudioDeviceItem(id: deviceID, name: deviceUID)
        }
        
        // Last resort: use device ID as name
        return AudioDeviceItem(id: deviceID, name: "Device \(deviceID)")
    }
    
    private func getOutputDeviceInfo(_ deviceID: AudioDeviceID) -> AudioDeviceItem? {
        // Check if this is an output device
        var outputPropertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var outputDataSize: UInt32 = 0
        let outputStatus = AudioObjectGetPropertyDataSize(
            deviceID,
            &outputPropertyAddress,
            0,
            nil,
            &outputDataSize
        )
        
        guard outputStatus == noErr && outputDataSize > 0 else {
            return nil
        }
        
        // Get device name - try CFString property first, fallback to C string
        var namePropertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        // Check if CFString property exists
        if AudioObjectHasProperty(deviceID, &namePropertyAddress) {
            // CFStringRef is a pointer, allocate space for the pointer value
            var nameDataSize: UInt32 = UInt32(MemoryLayout<CFString>.size)
            
            // Buffer to hold the CFStringRef pointer
            let namePtr = UnsafeMutablePointer<CFString?>.allocate(capacity: 1)
            defer {
                namePtr.deallocate()
            }
            namePtr.pointee = nil
            
            let nameStatus = AudioObjectGetPropertyData(
                deviceID,
                &namePropertyAddress,
                0,
                nil,
                &nameDataSize,
                namePtr
            )
            
            if nameStatus == noErr, let cfString = namePtr.pointee {
                // Convert CFString to Swift String (toll-free bridged)
                let deviceName = cfString as String
                return AudioDeviceItem(id: deviceID, name: deviceName)
            }
        }
        
        // Fallback: Use C string property (kAudioDevicePropertyDeviceName)
        var cStringPropertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var cStringDataSize: UInt32 = 0
        var cStringStatus = AudioObjectGetPropertyDataSize(
            deviceID,
            &cStringPropertyAddress,
            0,
            nil,
            &cStringDataSize
        )
        
        guard cStringStatus == noErr && cStringDataSize > 0 else {
            return AudioDeviceItem(id: deviceID, name: "Output Device \(deviceID)")
        }
        
        // Allocate buffer for C string
        let cStringBuffer = UnsafeMutablePointer<CChar>.allocate(capacity: Int(cStringDataSize))
        defer {
            cStringBuffer.deallocate()
        }
        
        cStringStatus = AudioObjectGetPropertyData(
            deviceID,
            &cStringPropertyAddress,
            0,
            nil,
            &cStringDataSize,
            cStringBuffer
        )
        
        guard cStringStatus == noErr else {
            return AudioDeviceItem(id: deviceID, name: "Output Device \(deviceID)")
        }
        
        // Convert C string to Swift String
        let deviceName = String(cString: cStringBuffer)
        return AudioDeviceItem(id: deviceID, name: deviceName)
    }
    
}

// MARK: - Sound Manager

class SoundManager {
    static let shared = SoundManager()
    
    private var feedbackSoundID: SystemSoundID = 0
    private var startSoundID: SystemSoundID = 0
    private var stopSoundID: SystemSoundID = 0
    
    private init() {
        feedbackSoundID = 1057  // Tink sound
        startSoundID = 1054     // Submarine sound
        stopSoundID = 1055      // Pop sound
    }
    
    func playFeedback() {
        AudioServicesPlaySystemSound(feedbackSoundID)
    }
    
    func playStartSound() {
        AudioServicesPlaySystemSound(startSoundID)
    }
    
    func playStopSound() {
        AudioServicesPlaySystemSound(stopSoundID)
    }
}

// MARK: - Device Selection Model

struct AudioDeviceItem: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
    
    var idRaw: Int {
        return Int(id)
    }
    
    static func == (lhs: AudioDeviceItem, rhs: AudioDeviceItem) -> Bool {
        return lhs.id == rhs.id
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let inputDeviceChanged = Notification.Name("inputDeviceChanged")
    static let outputDeviceChanged = Notification.Name("outputDeviceChanged")
    static let noiseSuppressionModeChanged = Notification.Name("noiseSuppressionModeChanged")
}
