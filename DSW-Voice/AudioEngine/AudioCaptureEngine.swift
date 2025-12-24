import AVFoundation
import AudioToolbox
import Combine

enum AudioCaptureError: Error, LocalizedError {
    case engineStartFailed
    case invalidSampleRate
    case noInputAvailable
    case permissionDenied
    case deviceNotFound
    
    var errorDescription: String? {
        switch self {
        case .engineStartFailed:
            return "Failed to start audio engine"
        case .invalidSampleRate:
            return "Invalid audio sample rate"
        case .noInputAvailable:
            return "No audio input device available"
        case .permissionDenied:
            return "Microphone access denied"
        case .deviceNotFound:
            return "Audio device not found"
        }
    }
}

class AudioCaptureEngine: ObservableObject {
    static let shared = AudioCaptureEngine()
    
    // MARK: - Published Properties
    @Published private(set) var isCapturing = false
    @Published private(set) var currentInputDevice: AudioDeviceID?
    @Published private(set) var inputLevel: Float = 0.0
    @Published private(set) var inputLevelHistory: [Float] = []
    @Published private(set) var error: AudioCaptureError?
    
    // MARK: - Private Properties
    private let engine = AVAudioEngine()
    private var inputNode: AVAudioInputNode!
    private let bufferSize: AVAudioFrameCount = 128  // Reduced for lower latency (~2.9ms at 44.1kHz)
    private var levelTimer: Timer?
    private let historyLimit = 100
    private var cancellables = Set<AnyCancellable>()
    private var voiceProcessingNode: AVAudioUnit?
    
    // Callbacks
    var onAudioBuffer: ((UnsafePointer<Float>, AVAudioFrameCount) -> Void)?
    
    private init() {
        inputNode = engine.inputNode
        
        // Listen for device changes
        NotificationCenter.default.publisher(for: .inputDeviceChanged)
            .sink { [weak self] notification in
                if let newDeviceID = notification.object as? AudioDeviceID? {
                    self?.handleDeviceChange(to: newDeviceID)
                }
            }
            .store(in: &cancellables)
        
        // Listen for noise suppression mode changes
        NotificationCenter.default.publisher(for: .noiseSuppressionModeChanged)
            .sink { [weak self] _ in
                self?.updateNoiseSuppressionMode()
            }
            .store(in: &cancellables)
    }
    
    // MARK: - Public Methods
    
    func requestPermission() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            error = .permissionDenied
            return false
        @unknown default:
            return false
        }
    }
    
    func startCapture() throws {
        guard !isCapturing else { return }
        
        // Set input device if one is selected
        if let inputDeviceID = AppSettings.shared.selectedInputDeviceID {
            setInputDevice(inputDeviceID)
        }
        
        guard engine.inputNode.inputFormat(forBus: 0).sampleRate > 0 else {
            throw AudioCaptureError.noInputAvailable
        }
        
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate >= 44100 else {
            throw AudioCaptureError.invalidSampleRate
        }
        
        inputNode.installTap(onBus: 0, bufferSize: bufferSize, format: format) { [weak self] buffer, time in
            self?.processAudioBuffer(buffer)
        }
        
        do {
            try engine.start()
            // Ensure UI updates happen on main thread
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.isCapturing = true
                self.error = nil
                self.startLevelMonitoring()
            }
            SoundManager.shared.playStartSound()
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.error = .engineStartFailed
            }
            throw AudioCaptureError.engineStartFailed
        }
    }
    
    private func setInputDevice(_ deviceID: AudioDeviceID) {
        // Use Core Audio to set the default input device
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var deviceIDValue = deviceID
        let dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            dataSize,
            &deviceIDValue
        )
        
        // Ensure UI updates happen on main thread
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if status == noErr {
                self.currentInputDevice = deviceID
            } else {
                print("Failed to set input device: \(status)")
                self.error = .deviceNotFound
            }
        }
    }
    
    func stopCapture() {
        guard isCapturing else { return }
        
        // Ensure all UI updates happen on main thread
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.inputNode.removeTap(onBus: 0)
            self.engine.stop()
            self.isCapturing = false
            self.stopLevelMonitoring()
        }
        SoundManager.shared.playStopSound()
    }
    
    func updateNoiseSuppressionMode() {
        // Called when mode changes - reconfigure audio engine
        // Ensure this runs on main thread
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.isCapturing {
                let wasCapturing = self.isCapturing
                self.stopCapture()
                if wasCapturing {
                    // Restart capture after a brief delay to ensure cleanup completes
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        do {
                            try self.startCapture()
                        } catch {
                            self.error = .engineStartFailed
                        }
                    }
                }
            }
        }
    }
    
    private func configureVoiceIsolation() {
        // Voice Isolation configuration placeholder
        // Full implementation requires AVAudioUnitVoiceProcessingIO
        // For macOS 13+, this would configure the audio engine with voice processing
    }
    
    private func removeVoiceIsolation() {
        // Remove voice isolation configuration
        if let node = voiceProcessingNode {
            engine.detach(node)
            voiceProcessingNode = nil
        }
    }
    
    func switchToDevice(_ deviceID: AudioDeviceID) {
        // Ensure all updates happen on main thread
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            guard self.isCapturing else {
                self.currentInputDevice = deviceID
                return
            }
            
            // Stop, switch, and restart
            let wasCapturing = self.isCapturing
            self.stopCapture()
            self.currentInputDevice = deviceID
            
            if wasCapturing {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    do {
                        try self.startCapture()
                    } catch {
                        self.error = .deviceNotFound
                    }
                }
            }
        }
    }
    
    // MARK: - Private Methods
    
    private func handleDeviceChange(to newDeviceID: AudioDeviceID?) {
        switchToDevice(newDeviceID ?? 0)
    }
    
    private func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard let audioBuffer = buffer.floatChannelData?[0] else { return }
        let frameCount = AVAudioFrameCount(buffer.frameLength)
        
        // Update level asynchronously to reduce latency
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            self?.updateLevel(audioBuffer, frameCount: frameCount)
        }
        
        // Process audio callback immediately (synchronous for lowest latency)
        onAudioBuffer?(audioBuffer, frameCount)
    }
    
    private func updateLevel(_ buffer: UnsafePointer<Float>, frameCount: AVAudioFrameCount) {
        var sum: Float = 0
        for i in 0..<Int(frameCount) {
            sum += buffer[i] * buffer[i]
        }
        let rms = sqrt(sum / Float(frameCount))
        let db = 20 * log10(max(rms, 0.0001))
        let normalizedLevel = max(0, min(1, (db + 60) / 60))
        
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.inputLevel = normalizedLevel
            self.inputLevelHistory.append(normalizedLevel)
            if self.inputLevelHistory.count > self.historyLimit {
                self.inputLevelHistory.removeFirst()
            }
        }
    }
    
    private func startLevelMonitoring() {
        levelTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            // Level is already updated in real-time via buffer processing
        }
    }
    
    private func stopLevelMonitoring() {
        levelTimer?.invalidate()
        levelTimer = nil
        DispatchQueue.main.async { [weak self] in
            self?.inputLevel = 0
            self?.inputLevelHistory.removeAll()
        }
    }
}
