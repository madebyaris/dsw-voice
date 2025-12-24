import AVFoundation
import AudioToolbox
import Combine

class VirtualMicrophoneDevice: ObservableObject {
    static let shared = VirtualMicrophoneDevice()
    
    // MARK: - Published Properties
    @Published private(set) var isCreated = false
    @Published private(set) var isStreaming = false
    @Published var deviceName = "VoiceClean Microphone"
    @Published private(set) var error: Error?
    
    // MARK: - Private Properties
    private var audioDeviceID: AudioDeviceID = 0
    private var isRunning = false
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var cancellables = Set<AnyCancellable>()
    
    private init() {
        // Listen for output device changes
        NotificationCenter.default.publisher(for: .outputDeviceChanged)
            .sink { [weak self] notification in
                if let newDeviceID = notification.object as? AudioDeviceID? {
                    self?.handleOutputDeviceChange(to: newDeviceID)
                }
            }
            .store(in: &cancellables)
    }
    
    // MARK: - Public Methods
    
    func createDevice() throws {
        guard !isCreated else { return }
        
        // Create engine for virtual device output
        audioEngine = AVAudioEngine()
        
        guard let audioEngine = audioEngine else {
            throw VirtualDeviceError.creationFailed(-1)
        }
        
        playerNode = AVAudioPlayerNode()
        audioEngine.attach(playerNode!)
        
        let mainMix = audioEngine.mainMixerNode
        let outputNode = audioEngine.outputNode
        
        // Use mono format to match input processing (mic is typically mono)
        // Sample rate should match what we're writing (48000)
        guard let playerFormat = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1) else {
            throw VirtualDeviceError.configurationFailed(-1)
        }
        
        // Connect player -> mixer -> output
        // Use the player format for the connection
        audioEngine.connect(playerNode!, to: mainMix, format: playerFormat)
        // Mixer will handle conversion to output format automatically (nil = use mixer's output format)
        audioEngine.connect(mainMix, to: outputNode, format: nil)
        
        // Set output device if one is selected
        if let outputDeviceID = AppSettings.shared.selectedOutputDeviceID {
            setOutputDevice(outputDeviceID)
        }
        
        // Store device name
        isCreated = true
    }
    
    private func setOutputDevice(_ deviceID: AudioDeviceID) {
        // Use Core Audio to set the default output device
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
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
        
        if status != noErr {
            print("Failed to set output device: \(status)")
        }
    }
    
    private func handleOutputDeviceChange(to newDeviceID: AudioDeviceID?) {
        guard isCreated, let deviceID = newDeviceID else { return }
        
        // If streaming, we need to restart to apply the change
        let wasStreaming = isStreaming
        if wasStreaming {
            stopStreaming()
            audioEngine?.stop()
        }
        
        setOutputDevice(deviceID)
        
        if wasStreaming {
            do {
                try audioEngine?.start()
                try startStreaming()
            } catch {
                print("Failed to restart streaming after device change: \(error)")
            }
        }
    }
    
    func destroyDevice() {
        guard isCreated else { return }
        
        stopStreaming()
        
        playerNode?.stop()
        audioEngine?.stop()
        
        playerNode = nil
        audioEngine = nil
        audioDeviceID = 0
        isCreated = false
        isStreaming = false
    }
    
    func startStreaming() throws {
        guard isCreated else {
            throw VirtualDeviceError.notCreated
        }
        
        guard !isStreaming else { return }
        
        do {
            try audioEngine?.start()
            playerNode?.play()
            isRunning = true
            isStreaming = true
        } catch {
            throw VirtualDeviceError.creationFailed(-1)
        }
    }
    
    func stopStreaming() {
        playerNode?.pause()
        isRunning = false
        isStreaming = false
    }
    
    func writeBuffer(_ buffer: AVAudioPCMBuffer) throws {
        guard isCreated else {
            print("ERROR: Virtual device not created")
            throw VirtualDeviceError.notCreated
        }
        
        guard isRunning, let playerNode = playerNode else {
            print("ERROR: Virtual device not running. isStreaming=\(isStreaming), playerNode=\(playerNode != nil)")
            throw VirtualDeviceError.notStreaming
        }
        
        // Schedule buffer synchronously - AVAudioPlayerNode.scheduleBuffer is thread-safe
        // But we need to ensure the engine is running
        guard let engine = audioEngine, engine.isRunning else {
            print("ERROR: Audio engine not running")
            throw VirtualDeviceError.notStreaming
        }
        
        // Schedule the buffer for playback
        playerNode.scheduleBuffer(buffer, at: nil, options: [])
    }
    
    // MARK: - Private Methods
    
    private func handleBufferCompletion() {
        // Handle buffer completion if needed
    }
}

// MARK: - Error Types

enum VirtualDeviceError: Error, LocalizedError {
    case creationFailed(OSStatus)
    case notCreated
    case notStreaming
    case invalidBuffer
    case writeFailed(OSStatus)
    case configurationFailed(OSStatus)
    
    var errorDescription: String? {
        switch self {
        case .creationFailed(let status):
            return "Failed to create virtual device: \(status)"
        case .notCreated:
            return "Virtual device not created"
        case .notStreaming:
            return "Virtual device not streaming"
        case .invalidBuffer:
            return "Invalid audio buffer"
        case .writeFailed(let status):
            return "Failed to write to virtual device: \(status)"
        case .configurationFailed(let status):
            return "Failed to configure virtual device: \(status)"
        }
    }
}
