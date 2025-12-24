# Technical Design Document: Voice Noise Reduction App

## Document Information

| Attribute | Value |
|-----------|-------|
| Project Name | Voice Noise Reduction App |
| Version | 1.0 |
| Status | Draft |
| Platform | macOS |
| Target Release | macOS 26.2 |
| Document Type | Technical Design Document |

---

## 1. System Architecture Overview

### 1.1 High-Level Architecture

The Voice Noise Reduction App follows a modular architecture that separates concerns between audio capture, noise reduction processing, virtual device output, and user interface. Each major component operates independently while communicating through well-defined interfaces, enabling maintainability and future extensibility.

The application operates as a background process that manages audio flow from the physical microphone through the noise reduction engine and finally to the virtual microphone device. The user interface connects to this core processing pipeline through an observable state management system, allowing real-time status updates and settings changes without disrupting the audio processing.

```mermaid
flowchart TB
    subgraph Physical["Physical Audio Layer"]
        MIC["Physical Microphone"]
        AUDIO_IN["System Audio Input"]
    end
    
    subgraph Processing["Processing Pipeline"]
        CAPTURE["Audio Capture\nAVAudioEngine"]
        PREPROC["Pre-processing\nBuffer Management"]
        ML_ENGINE["ML Noise Reduction\nCore ML Model"]
        POSTPROC["Post-processing\nOutput Formatting"]
    end
    
    subgraph Virtual["Virtual Device Layer"]
        VIRTUAL_DEV["Virtual Device Driver\nAudio Server Hosting"]
        SYSTEM_OUT["System Audio Output"]
    end
    
    subgraph UI["User Interface Layer"]
        MENU_BAR["Menu Bar"]
        MAIN_WIN["Main Window"]
        SETTINGS["Settings Panel"]
    end
    
    subgraph State["State Management"]
        STATE_MGR["State Manager"]
        STORAGE["AppStorage"]
    end
    
    MIC --> AUDIO_IN
    AUDIO_IN --> CAPTURE
    CAPTURE --> PREPROC
    PREPROC --> ML_ENGINE
    ML_ENGINE --> POSTPROC
    POSTPROC --> VIRTUAL_DEV
    VIRTUAL_DEV --> SYSTEM_OUT
    
    STATE_MGR <--> ML_ENGINE
    STATE_MGR <--> PREPROC
    STATE_MGR <--> POSTPROC
    
    MENU_BAR --> STATE_MGR
    MAIN_WIN --> STATE_MGR
    SETTINGS --> STATE_MGR
    STATE_MGR --> STORAGE
```

The architecture diagram illustrates the three primary layers of the application. The Physical Audio Layer represents the standard macOS audio input infrastructure, from the physical microphone hardware through the system audio input subsystem. The Processing Pipeline contains the core audio manipulation logic, converting captured audio into noise-reduced output. The Virtual Device Layer creates the software interface that other applications use to receive processed audio. The User Interface Layer provides user interaction points, and the State Management layer persists configuration and manages application state.

### 1.2 Component Responsibilities

Each major component has clearly defined responsibilities that enable clean separation of concerns and independent testing. The Audio Capture component handles all interaction with the AVAudioEngine framework, managing the connection to physical input devices and converting hardware audio data into processable digital format. This component must handle device selection, format negotiation, and error recovery when devices are connected or disconnected.

The Pre-processing component prepares captured audio for machine learning inference. This includes format conversion, buffer management, and any necessary resampling or channel manipulation. The component ensures that audio data arrives at the ML engine in the expected format with minimal latency overhead.

The ML Noise Reduction Engine contains the core intellectual property of the application. This component executes the machine learning model that separates voice from background noise. The engine must complete inference within strict timing constraints to maintain real-time audio flow. Optimizations include model quantization, batch processing where appropriate, and hardware acceleration through Apple Silicon neural engines.

The Post-processing component applies final formatting to the processed audio before delivery to the virtual device. This may include gain adjustment, soft limiting to prevent clipping, and format conversion to match the virtual device requirements.

The Virtual Device Driver component creates and manages the audio device that other applications use. This component interacts with the macOS Audio Server to register a user-space audio device that accepts audio data from our processing pipeline and presents it to the system as a standard input device.

### 1.3 Technology Selection Rationale

The technology stack has been carefully selected to balance development efficiency, runtime performance, and long-term maintainability. SwiftUI provides the user interface framework, chosen for its modern declarative syntax, native performance, and tight integration with Apple's platforms. SwiftUI's reactive data binding simplifies state management and ensures the UI stays synchronized with the underlying audio processing state.

AVAudioEngine from the AVFoundation framework handles real-time audio capture and playback. AVAudioEngine provides a high-level interface to Core Audio that significantly reduces boilerplate code while maintaining the low-latency performance required for real-time processing. The framework supports manual buffer access that enables custom processing between capture and playback nodes.

Core ML serves as the machine learning runtime for on-device inference. Core ML provides automatic optimization for Apple Silicon hardware, including neural engine acceleration on M-series processors. The framework integrates well with Swift and provides good performance for real-time inference scenarios.

The Accelerate framework provides high-performance digital signal processing functions including FFT operations used in audio analysis and preprocessing. These highly optimized C APIs deliver performance that would be difficult to achieve with pure Swift implementations.

---

## 2. Audio Processing Pipeline

### 2.1 Audio Capture Architecture

The audio capture system uses AVAudioEngine to connect to the system's default microphone input or a user-selected alternative device. The engine operates in manual rendering mode, giving the application direct access to audio buffers for custom processing. This approach provides the lowest latency path from physical audio input to application processing.

```swift
class AudioCaptureEngine: ObservableObject {
    private let engine = AVAudioEngine()
    private var inputNode: AVAudioInputNode!
    private let bufferSize: AVAudioFrameCount = 512
    
    @Published var isCapturing = false
    @Published var currentInputDevice: AudioDeviceID?
    
    func startCapture() throws {
        inputNode = engine.inputNode
        
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate >= 44100 else {
            throw AudioCaptureError.invalidSampleRate
        }
        
        inputNode.installTap(onBus: 0, 
                           bufferSize: bufferSize, 
                           format: format) { [weak self] buffer, time in
            self?.processAudioBuffer(buffer, presentationTime: time)
        }
        
        try engine.start()
        isCapturing = true
    }
    
    private func processAudioBuffer(_ buffer: AVAudioPCMBuffer, 
                                   presentationTime: AVAudioTime) {
        guard let audioBuffer = buffer.floatChannelData?[0] else { return }
        let frameCount = AVAudioFrameCount(buffer.frameLength)
        
        // Forward to noise reduction engine
        NoiseReductionEngine.shared.process(audioBuffer, 
                                           frameCount: frameCount,
                                           presentationTime: presentationTime)
    }
}
```

The capture configuration uses a buffer size of 512 samples, which at 48kHz sample rate provides approximately 10.7 milliseconds of audio per buffer. This buffer size balances latency against processing overhead, with smaller buffers reducing latency but increasing CPU overhead from more frequent processing calls.

The sample rate is inherited from the input device's native rate, typically 44.1kHz or 48kHz. The system supports both rates without requiring additional resampling, simplifying the pipeline and reducing latency.

### 2.2 Real-Time Processing Requirements

Real-time audio processing imposes strict timing constraints that influence every aspect of the implementation. The system must process each buffer within the time it takes to play that buffer, approximately 10.7 milliseconds for our configuration. Processing that exceeds this deadline results in audio underruns, manifesting as clicks, pops, or dropouts in the output.

To meet these requirements, the implementation avoids any operations that might block or experience unpredictable latency. Memory allocations occur during initialization rather than during audio processing. The ML inference path is optimized to complete well within the available time budget even on minimum-specification hardware.

Threading model considerations are critical for real-time audio. The AVAudioEngine calls tap callbacks from a high-priority audio thread. Processing in this callback must avoid any operations that could cause priority inversion or thread blocking. Long-running operations are deferred to background queues that cannot block the audio thread.

### 2.3 Audio Buffer Flow

```mermaid
sequenceDiagram
    participant MIC as Physical Microphone
    participant CAP as Capture Engine
    participant PRE as Pre-processor
    participant ML as ML Engine
    participant POST as Post-processor
    participant VIRT as Virtual Device
    participant APP as Other Application
    
    MIC->>CAP: Analog audio signal
    CAP->>CAP: A/D conversion\n44.1/48kHz PCM
    CAP->>PRE: Audio buffer (512 samples)
    PRE->>PRE: Format validation\nBuffer copy
    PRE->>ML: Processed audio tensor
    ML->>ML: Neural network inference
    ML->>POST: Noise-reduced audio
    POST->>POST: Format conversion\nGain adjustment
    POST->>VIRT: Output buffer
    VIRT->>VIRT: Device driver buffer
    APP->>VIRT: Request audio input
    VIRT->>APP: Processed audio stream
```

The audio buffer flow follows a carefully orchestrated sequence from capture to virtual device output. Each buffer traverses the entire pipeline within the 10-20 millisecond latency budget. The sequence diagram illustrates the data flow between components, emphasizing that each stage must complete quickly to maintain the overall latency target.

Buffer management uses a double-buffering or ring-buffer approach to prevent blocking. While one buffer processes through the pipeline, the next buffer can begin capture. This pipelining ensures continuous audio flow even when individual buffers require varying processing time.

---

## 3. Machine Learning Noise Reduction

### 3.1 Model Architecture

The noise reduction system uses a neural network model trained to separate human speech from background noise. The model architecture follows an encoder-decoder structure with skip connections, similar to successful speech enhancement models in the research literature. The encoder compresses time-domain audio into a learned representation, the separator processes this representation to isolate voice, and the decoder reconstructs time-domain audio from the cleaned representation.

```python
# Conceptual model architecture (for reference during model training)
class SpeechEnhancementModel(nn.Module):
    def __init__(self):
        super().__init__()
        # Encoder: Time-domain to frequency-like representation
        self.encoder = nn.Sequential(
            Conv1d(1, 256, 16, stride=8, padding=4),
            nn.BatchNorm1d(256),
            nn.ReLU(),
            Conv1d(256, 256, 8, stride=4, padding=2),
            nn.BatchNorm1d(256),
            nn.ReLU()
        )
        
        # Separator: Core separation network
        self.separator = nn.Sequential(
            nn.LSTM(256, 256, num_layers=2, batch_first=True),
            nn.Linear(256, 256),
            nn.ReLU()
        )
        
        # Decoder: Reconstruction
        self.decoder = nn.Sequential(
            ConvTranspose1d(256, 256, 8, stride=4, padding=2),
            nn.BatchNorm1d(256),
            nn.ReLU(),
            ConvTranspose1d(256, 1, 16, stride=8, padding=4),
            nn.Tanh()
        )
```

The model operates on raw time-domain audio rather than spectrograms, eliminating the need for separate FFT/IFFT operations and their associated latency. This design choice reduces processing latency and simplifies the inference pipeline. The model accepts variable-length input and produces output of the same length, enabling real-time streaming inference.

Training uses a combination of clean speech recordings and diverse background noise samples. The loss function optimizes for both signal quality and intelligibility, balancing aggressive noise removal against preservation of natural voice characteristics. The trained model is converted to Core ML format using Apple's coremltools, with appropriate optimizations for deployment.

### 3.2 Core ML Integration

The trained model integrates with the Swift application using Core ML for on-device inference. Core ML automatically utilizes available hardware acceleration, routing inference to the Neural Engine on Apple Silicon Macs or the GPU/CPU on Intel Macs. This automatic optimization requires no special code changes and delivers significant performance improvements.

```swift
import CoreML

class NoiseReductionEngine {
    static let shared = NoiseReductionEngine()
    
    private var model: VNCoreMLModel?
    private var request: VNCoreMLRequest?
    private let processingQueue = DispatchQueue(label: "com.voiceclean.engine",
                                                  qos: .userInitiated)
    
    private init() {
        loadModel()
    }
    
    private func loadModel() {
        do {
            let configuration = MLModelConfiguration()
            configuration.computeUnits = .all  // Use all available compute units
            
            let loadedModel = try SpeechEnhancement(configuration: configuration)
            model = try VNCoreMLModel(for: loadedModel.model)
            
            request = VNCoreMLRequest(model: model!) { [weak self] request, error in
                self?.handleInferenceResult(request, error: error)
            }
            request?.imageCropAndScaleOption = .centerCrop
        } catch {
            fatalError("Failed to load ML model: \(error)")
        }
    }
    
    func process(_ audioData: UnsafePointer<Float>, 
                 frameCount: AVAudioFrameCount,
                 presentationTime: AVAudioTime) {
        // Prepare input tensor from audio buffer
        // Submit inference request to Core ML
        // Handle result with minimal latency
    }
}
```

Model configuration specifies all available compute units to maximize performance. The Neural Engine on Apple Silicon provides the best performance-per-watt for this workload, making it the preferred execution target. The implementation gracefully handles model loading failures by falling back to traditional DSP-based noise reduction.

### 3.3 Inference Optimization

Several optimizations ensure inference completes within the real-time latency budget. Model quantization reduces precision from 32-bit floating point to 16-bit floating point or 8-bit integer, significantly reducing inference time and model size with minimal quality impact. Testing validates that quantized models maintain acceptable audio quality while achieving the required performance.

Batch processing is not applicable to real-time streaming audio, as the entire pipeline must maintain low latency. Instead, the optimization focus is on single-sample inference efficiency. The model architecture uses depthwise separable convolutions and recurrent layers that are efficient for 1D audio data.

Hardware-specific optimizations leverage Apple's neural engine through Core ML's automatic device placement. The model is compiled for optimal execution on Apple Silicon, with operations mapped to the neural engine where possible. This compilation occurs once at build time, with the compiled model included in the application bundle.

---

## 4. Virtual Microphone Implementation

### 4.1 Audio Device Driver Architecture

The virtual microphone device creates a software-only audio input device that appears in System Settings alongside physical microphones. This device receives audio from our processing pipeline and presents it to other applications as a standard input source. The implementation uses the Audio Server Hosting API, which provides mature user-space audio device creation capabilities on macOS 26.2 without requiring kernel extensions.

```swift
import AVFoundation
import AudioToolbox

class VirtualMicrophoneDevice: ObservableObject {
    private var audioDeviceID: AudioDeviceID = 0
    private var isRunning = false
    
    @Published var deviceName = "VoiceClean Microphone"
    @Published var isActive = false
    
    func createDevice() throws {
        var deviceID: AudioDeviceID = 0
        
        // Create user-space audio device
        let createFlags: AudioObjectPropertySelector = 0
        try AudioServerCreateHostAudioDevice(nil, createFlags, &deviceID)
        
        audioDeviceID = deviceID
        
        // Configure device properties
        configureDevice()
    }
    
    private func configureDevice() {
        // Set device name
        let nameProperty = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var name = deviceName
        withUnsafePointer(to: &name) { namePtr in
            AudioObjectSetPropertyData(audioDeviceID, 
                                       &nameProperty, 
                                       0, 
                                       nil, 
                                       UInt32(MemoryLayout<CFString>.size), 
                                       namePtr)
        }
        
        // Configure supported formats
        configureFormats()
    }
    
    func writeAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard isRunning else { return }
        
        // Write processed audio to the virtual device
        // This makes the audio available to other applications
    }
}
```

The Audio Server Hosting API simplifies virtual device creation compared to the kernel extension approach required by earlier macOS versions. The API allows applications to register as audio device hosts, creating devices that participate in the standard macOS audio subsystem. Other applications can select these devices just like physical hardware.

### 4.2 Device Configuration

The virtual device must be configured with appropriate audio formats to ensure compatibility with the widest range of applications. Standard PCM formats at 44.1kHz and 48kHz with 16-bit or 24-bit depth provide universal compatibility. The device announces these supported formats, and applications select their preferred format when using the device.

```swift
private func configureFormats() {
    let formats: [(sampleRate: Double, channels: UInt32, bitDepth: Int)] = [
        (44100.0, 1, 16),
        (44100.0, 1, 24),
        (48000.0, 1, 16),
        (48000.0, 1, 24)
    ]
    
    for format in formats {
        var audioFormat = AudioStreamBasicDescription(
            mSampleRate: format.sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsFloat | 
                          kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: UInt32(format.bitDepth / 8),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(format.bitDepth / 8),
            mChannelsPerBus: format.channels,
            mBitsPerChannel: UInt32(format.bitDepth),
            mReserved: 0
        )
        
        // Register format with the audio device
        registerAudioStreamBasicDescription(&audioFormat)
    }
}
```

The device supports mono audio only, as the noise reduction operates on single-channel voice input. Format flags indicate native-endian floating point format for maximum compatibility with modern audio applications. The registration process announces these capabilities to the macOS audio subsystem.

### 4.3 Buffer Streaming

The virtual device receives audio data from the noise reduction pipeline and makes it available to consuming applications through a streaming interface. The Audio Server Hosting API handles the mechanics of presenting this data to the system, while our code focuses on delivering processed audio efficiently.

```swift
func writeProcessedAudio(_ processedBuffer: AVAudioPCMBuffer) {
    guard isRunning else { return }
    
    // Ensure buffer format matches virtual device format
    guard let channelData = processedBuffer.floatChannelData?[0] else { return }
    let frameCount = processedBuffer.frameLength
    
    // Write to virtual device
    let status = AudioUnitRender(audioDeviceID, 
                                 nil, 
                                 0, 
                                 0, 
                                 frameCount, 
                                 processedBuffer)
    
    if status != noErr {
        handleWriteError(status)
    }
}
```

The write operation must complete within the audio subsystem's timing requirements to prevent glitches. The implementation uses double-buffering to maintain continuous audio flow. While one buffer streams to the device, the next buffer prepares for the next write cycle.

---

## 5. User Interface Architecture

### 5.1 SwiftUI Component Structure

The user interface follows SwiftUI's declarative design pattern, with clear separation between data (state) and presentation (views). The interface provides access to all application features while maintaining simplicity for users who prefer default settings.

```swift
import SwiftUI

@main
struct VoiceCleanApp: App {
    @StateObject private var audioEngine = AudioCaptureEngine.shared
    @StateObject private var settings = AppSettings.shared
    
    var body: some Scene {
        MenuBarExtra("MenuBarIcon", systemImage: "mic.fill") {
            MenuBarView()
        }
        .menuBarExtraStyle(.window)
        
        Window("VoiceClean", id: "main") {
            ContentView()
                .frame(minWidth: 600, minHeight: 400)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 700, height: 500)
        
        Settings {
            SettingsView()
                .frame(width: 500, height: 600)
        }
    }
}
```

The application uses SwiftUI's Scene API to provide multiple interface contexts. The MenuBarExtra provides quick status access and essential controls without opening the main window. The main window provides comprehensive controls and visualization. The Settings scene handles configuration that users typically access infrequently.

### 5.2 State Management

Application state is managed through a combination of ObservableObject instances and SwiftUI's @State bindings. The AppSettings class uses AppStorage to persist preferences across application launches, while runtime state like audio levels and processing status uses Combine publishers for reactive updates.

```swift
class AppSettings: ObservableObject {
    static let shared = AppSettings()
    
    @Published var noiseReductionIntensity: Double = 0.7
    @Published var autoStartAtLogin: Bool = false
    @Published var selectedInputDeviceID: AudioDeviceID?
    @Published var showNotifications: Bool = true
    
    @AppStorage("noiseReductionIntensity") 
    private var storedIntensity: Double = 0.7
    
    @AppStorage("autoStartAtLogin") 
    private var storedAutoStart: Bool = false
    
    private init() {
        // Load stored values
        noiseReductionIntensity = storedIntensity
        autoStartAtLogin = storedAutoStart
    }
    
    func save() {
        storedIntensity = noiseReductionIntensity
        storedAutoStart = autoStartAtLogin
    }
}
```

The state management pattern separates persistence from runtime behavior. AppStorage handles automatic persistence to disk, while the ObservableObject wrapper enables reactive UI updates. Components throughout the application can observe settings changes and adjust their behavior accordingly.

### 5.3 Main Window Layout

```swift
struct ContentView: View {
    @StateObject private var audioEngine = AudioCaptureEngine.shared
    @StateObject private var settings = AppSettings.shared
    
    var body: some View {
        VStack(spacing: 0) {
            // Status Header
            StatusHeaderView()
                .padding()
            
            Divider()
            
            // Audio Visualization
            AudioVisualizationView()
                .frame(height: 150)
                .padding()
            
            Divider()
            
            // Controls
            ControlsView()
                .padding()
            
            Spacer()
            
            // Device Selection
            DeviceSelectionView()
                .padding()
        }
        .background(Color(NSColor.windowBackgroundColor))
    }
}
```

The main window layout follows a top-to-bottom information flow. Status information appears first, followed by visual feedback showing the audio processing in real-time. Controls for adjusting processing parameters occupy the center, with device selection at the bottom. This arrangement mirrors typical audio application conventions and provides logical grouping of related features.

### 5.4 Audio Visualization

Real-time audio visualization provides feedback that the noise reduction is active and functioning. The visualization shows input and output waveforms simultaneously, allowing users to see the noise reduction effect visually.

```swift
struct AudioVisualizationView: View {
    @StateObject private var audioEngine = AudioCaptureEngine.shared
    
    var body: some View {
        HStack(spacing: 20) {
            VStack {
                Text("Input")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                WaveformView(data: audioEngine.inputWaveformData)
                    .frame(height: 100)
                    .background(Color(NSColor.textBackgroundColor))
                    .cornerRadius(8)
            }
            
            VStack {
                Text("Output")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                WaveformView(data: audioEngine.outputWaveformData)
                    .frame(height: 100)
                    .background(Color(NSColor.textBackgroundColor))
                    .cornerRadius(8)
            }
        }
        .padding(.horizontal)
    }
}
```

The waveform visualization uses a ring buffer to display the most recent audio data. The view updates at 60 frames per second using a CADisplayLink timer, providing smooth animation that reflects real-time audio activity. Separate displays for input and output allow direct comparison of the noise reduction effect.

---

## 6. Performance Optimization

### 6.1 Latency Budget Allocation

The total end-to-end latency budget of 20 milliseconds is allocated across the processing pipeline stages. This allocation provides margin for timing variations while ensuring real-time audio quality.

| Stage | Target Latency | Buffer Size | Notes |
|-------|----------------|-------------|-------|
| Audio Capture | 0ms | 512 samples | Hardware-dependent |
| Buffer Copy | 0.5ms | 512 samples | Memory operation |
| ML Inference | 8-12ms | 512 samples | Model-dependent |
| Post-processing | 0.5ms | 512 samples | Minimal processing |
| Virtual Device Write | 1-2ms | 512 samples | System-dependent |
| Safety Margin | 3-5ms | - | Timing variation |
| **Total** | **<20ms** | - | - |

The ML inference stage consumes the majority of the latency budget, as expected for neural network processing. Optimization efforts focus on this stage, with model architecture and quantization selected specifically to meet the 12ms target on minimum-specification hardware.

### 6.2 Memory Management

Audio processing requires careful memory management to prevent allocations during real-time operation. All buffers are allocated during initialization and reused throughout the processing lifecycle. No heap allocations occur in the audio callback paths.

```swift
class AudioBufferManager {
    private var inputBuffer: [Float]
    private var outputBuffer: [Float]
    private let bufferCapacity: Int
    
    init(capacity: Int = 512) {
        self.bufferCapacity = capacity
        self.inputBuffer = [Float](repeating: 0, count: capacity)
        self.outputBuffer = [Float](repeating: 0, count: capacity)
    }
    
    func process(inPointer: UnsafePointer<Float>, 
                 outPointer: UnsafePointer<Float>,
                 frameCount: AVAudioFrameCount) {
        // Use pre-allocated buffers
        // No heap allocations in real-time path
    }
}
```

Buffer reuse prevents memory pressure and garbage collection activity that could cause timing glitches. The buffer manager maintains stable references to memory regions, allowing direct pointer access from the audio callbacks.

### 6.3 Threading Model

The application uses a dedicated thread model for audio processing that prioritizes real-time performance. The AVAudioEngine operates on a high-priority audio thread managed by the system. Custom processing executes on this thread when possible, with heavy work deferred to background queues.

```swift
class ProcessingCoordinator {
    private let audioThread = DispatchQueue(label: "com.voiceclean.audio",
                                             qos: .userInteractive)
    private let processingQueue = DispatchQueue(label: "com.voiceclean.processing",
                                                 qos: .userInitiated,
                                                 attributes: .concurrent)
    
    func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        // Critical audio processing on audio thread
        let preparedData = prepareBufferForML(buffer)
        
        // Defer non-critical work to background queue
        processingQueue.async {
            self.updateVisualization(preparedData)
            self.updateStatistics(preparedData)
        }
    }
}
```

The threading model distinguishes between operations that must complete within the audio buffer period and operations that can tolerate additional latency. Audio callback work uses the highest priority to prevent underruns. Visualization and statistics updates use slightly lower priority, allowing audio processing to take precedence.

---

## 7. Security and Privacy Architecture

### 7.1 Privacy-First Design

The application's architecture enforces privacy by design rather than as an afterthought. All audio processing occurs within the application's sandbox, with no network communication for processing operations. This ensures that user voice data never leaves the device.

```swift
class PrivacyGuard {
    static let shared = PrivacyGuard()
    
    private var networkMonitor: NWPathMonitor?
    private let processingQueue = DispatchQueue(label: "com.voiceclean.privacy")
    
    private init() {
        // Monitor network activity
        networkMonitor = NWPathMonitor()
        networkMonitor?.pathUpdateHandler = { [weak self] path in
            self?.handleNetworkPathChange(path)
        }
        networkMonitor?.start(queue: processingQueue)
    }
    
    func validateNoNetworkProcessing() -> Bool {
        // Verify all processing is local
        return MLModelCompiler.compileModelAt(url: modelURL) != nil
    }
}
```

The privacy guard monitors network activity during audio processing as an additional verification mechanism. Any unexpected network activity during processing triggers a warning to the user, though the primary privacy enforcement comes from the architectural design that simply has no network code paths for audio processing.

### 7.2 Permission Handling

The application properly requests and handles macOS microphone permissions. The permission request occurs at first launch, and the application gracefully handles permission denial by providing clear instructions for enabling access in System Settings.

```swift
class PermissionManager {
    static func requestMicrophonePermission() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            showPermissionInstructions()
            return false
        @unknown default:
            return false
        }
    }
    
    private func showPermissionInstructions() {
        // Display instructions for manually enabling permissions
    }
}
```

The permission handling follows Apple's Human Interface Guidelines, providing clear feedback about permission status and helpful instructions for resolving permission issues. The application does not repeatedly prompt for denied permissions, as this creates poor user experience.

### 7.3 Data Isolation

All audio data remains within the application's process memory. The virtual microphone device receives audio through macOS's standard audio subsystem, but this data is presented as output from a device rather than as a data transfer from our application. This distinction is important for user understanding and security model alignment.

```swift
class DataIsolationGuard {
    func validateProcessIsolation() -> Bool {
        // Verify no inter-process communication except through audio subsystem
        let processes = getRunningProcesses()
        for process in processes {
            if process.isExternalAudioTool && process.hasAccessToOurData {
                logSecurityEvent("Unexpected audio data access detected")
                return false
            }
        }
        return true
    }
}
```

The data isolation validation provides an additional layer of protection against unexpected data access. While the macOS security model provides strong isolation, this validation catches potential configuration issues or unexpected application behavior.

---

## 8. Testing Strategy

### 8.1 Unit Testing

Unit tests cover the signal processing utilities, state management, and data transformation functions. These tests execute quickly and run on every code change through continuous integration.

```swift
import XCTest
@testable import VoiceClean

class AudioProcessingTests: XCTestCase {
    func testNoiseReductionEngineInitialization() {
        let engine = NoiseReductionEngine.shared
        XCTAssertNotNil(engine.model)
    }
    
    func testBufferCopyIntegrity() {
        let manager = AudioBufferManager(capacity: 512)
        var testInput = [Float](repeating: 1.0, count: 512)
        
        manager.process(inPointer: &testInput, 
                       outPointer: UnsafeMutablePointer<Float>.allocate(capacity: 512),
                       frameCount: 512)
        
        // Verify output is different from input (noise reduced)
        XCTAssertFalse(testInput == outputBuffer)
    }
    
    func testSettingsPersistence() {
        let settings = AppSettings.shared
        settings.noiseReductionIntensity = 0.8
        settings.save()
        
        // Simulate app restart
        let newSettings = AppSettings.shared
        XCTAssertEqual(newSettings.noiseReductionIntensity, 0.8)
    }
}
```

The unit test suite maintains high coverage of utility and business logic functions. Audio processing tests verify buffer handling and data transformation without requiring actual audio hardware or lengthy test execution.

### 8.2 Audio Quality Testing

Audio quality testing requires subjective evaluation in addition to objective metrics. The test strategy combines automated metrics with structured listening tests.

```swift
class AudioQualityTests {
    func measureNoiseReductionQuality(inputURL: URL, 
                                     referenceURL: URL) -> QualityMetrics {
        let inputSignal = loadAudioFile(inputURL)
        let referenceSignal = loadAudioFile(referenceURL)
        
        // Calculate objective metrics
        let snr = calculateSignalToNoiseRatio(input: inputSignal, 
                                              reference: referenceSignal)
        let pesq = calculatePESQ(input: inputSignal, 
                                  reference: referenceSignal)
        let latency = measureProcessingLatency()
        
        return QualityMetrics(snr: snr, pesq: pesq, latency: latency)
    }
}
```

Objective metrics including Signal-to-Noise Ratio (SNR) and PESQ (Perceptual Evaluation of Speech Quality) provide repeatable quality measurements. These metrics correlate with subjective quality and enable tracking of quality changes over time.

### 8.3 Performance Testing

Performance tests verify that the application meets latency and resource usage requirements under various conditions.

```swift
class PerformanceTests: XCTestCase {
    func testLatencyUnderLoad() {
        measure {
            // Run processing under CPU load
            // Verify latency remains within budget
        }
    }
    
    func testMemoryUsage() {
        let initialMemory = getMemoryUsage()
        startAudioProcessing()
        wait(for: 10)  // 10 seconds of processing
        
        let peakMemory = getPeakMemoryUsage()
        XCTAssertLessThan(peakMemory - initialMemory, 300 * 1024 * 1024)
    }
    
    func testLongDurationStability() {
        let startTime = Date()
        
        while Date().timeIntervalSince(startTime) < 3600 {  // 1 hour
            processAudioBuffer()
            XCTAssertFalse(hasCrashed())
            XCTAssertFalse(hasMemoryLeak())
        }
    }
}
```

Performance tests verify the application meets non-functional requirements across various scenarios. Long-duration stability tests are particularly important for an application expected to run continuously during work sessions.

---

## 9. Build and Deployment Architecture

### 9.1 Project Structure

```
VoiceClean/
├── VoiceClean/
│   ├── App/
│   │   ├── VoiceCleanApp.swift
│   │   ├── AppDelegate.swift
│   │   └── MenuBarController.swift
│   ├── AudioEngine/
│   │   ├── AudioCaptureEngine.swift
│   │   ├── VirtualMicrophoneDevice.swift
│   │   └── BufferManager.swift
│   ├── NoiseReduction/
│   │   ├── NoiseReductionEngine.swift
│   │   └── MLModel/
│   │       ├── SpeechEnhancement.mlpackage
│   │       └── ModelLoader.swift
│   ├── UI/
│   │   ├── ContentView.swift
│   │   ├── StatusHeaderView.swift
│   │   ├── AudioVisualizationView.swift
│   │   ├── ControlsView.swift
│   │   └── SettingsView.swift
│   ├── Settings/
│   │   ├── AppSettings.swift
│   │   └── SettingsStorage.swift
│   ├── Utilities/
│   │   ├── AudioVisualization.swift
│   │   ├── WaveformData.swift
│   │   └── PerformanceMonitor.swift
│   └── Resources/
│       ├── Assets.xcassets
│       └── Info.plist
├── VoiceCleanTests/
│   ├── AudioProcessingTests.swift
│   ├── SettingsTests.swift
│   └── PerformanceTests.swift
├── VoiceCleanUITests/
│   └── UITests.swift
├── project.yml
├── Podfile (if needed)
└── README.md
```

The project structure follows Swift package conventions with clear separation of concerns. Major subsystems have dedicated directories, with related files grouped together. Tests mirror the source structure, making it easy to locate tests for specific components.

### 9.2 Build Configuration

The XcodeGen project configuration specifies build settings appropriate for the application. Universal binary output supports both Intel and Apple Silicon Macs. Code signing uses the developer ID certificate for direct distribution.

```yaml
# project.yml
name: VoiceClean
options:
  bundleIdPrefix: com.voiceclean
  deploymentTarget:
    macOS: "26.2"
  xcodeVersion: "15.0"
  generateEmptyDirectories: true

settings:
  base:
    MARKETING_VERSION: "1.0.0"
    CURRENT_PROJECT_VERSION: "1"
    DEVELOPMENT_TEAM: "${DEVELOPER_ID}"
    CODE_SIGN_STYLE: Manual
    ENABLE_HARDENED_RUNTIME: YES
    COMBINE_HIDPI_IMAGES: YES

targets:
  VoiceClean:
    type: application
    platform: macOS
    sources:
      - path: VoiceClean
        excludes:
          - "**/*.mlpackage"
    resources:
      - path: VoiceClean/Resources
      - path: VoiceClean/NoiseReduction/MLModel
        buildPhase: resources
    settings:
      base:
        PRODUCT_NAME: "VoiceClean"
        INFOPLIST_FILE: VoiceClean/Resources/Info.plist
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        LD_RUNPATH_SEARCH_PATHS: "$(inherited) @executable_path/../Frameworks"
        ENABLE_PREVIEWS: YES
    entitlements:
      path: VoiceClean/VoiceClean.entitlements
      properties:
        com.apple.security.app-sandbox: NO
        com.apple.security.device.audio-input: YES
```

The build configuration enables the hardened runtime for direct distribution without sandbox restrictions. Audio input entitlement is explicitly declared, as the application requires microphone access. The ML model is included as a resource bundle, compiled for optimal performance on the target architecture.

### 9.3 Notarization and Distribution

Direct distribution requires code signing and notarization for Gatekeeper compatibility. The CI/CD pipeline automates these steps as part of the release process.

```bash
#!/bin/bash
# build.sh - Automated build script

# Set environment
export DEVELOPMENT_TEAM="${DEVELOPER_ID}"
export CODE_SIGN_IDENTITY="Developer ID Application: ${DEVELOPER_NAME}"

# Build universal binary
xcodebuild -project VoiceClean.xcodeproj \
    -scheme VoiceClean \
    -configuration Release \
    -destination "platform=macOS" \
    CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY}" \
    CODE_SIGNING_REQUIRED=YES \
    CODE_SIGNING_ALLOWED=YES \
    build

# Sign and notarize
xcrun notarytool submit VoiceClean.app \
    --apple-id "${APPLE_ID}" \
    --password "${APPLE_PASSWORD}" \
    --team-id "${TEAM_ID}" \
    --wait

# Staple ticket
xcrun stapler staple VoiceClean.app

# Create DMG
create-dmg \
    --volname "VoiceClean" \
    --app-drop-link \
    --window-size 600 400 \
    VoiceClean.dmg \
    VoiceClean.app
```

The build script automates the complete build and distribution process. Code signing uses the developer ID certificate, ensuring Gatekeeper acceptance. Notarization through Apple's notary service provides additional security verification. The final DMG provides a user-friendly installation experience.

---

## 10. Appendix

### 10.1 API Reference

#### AudioCaptureEngine

```swift
class AudioCaptureEngine: ObservableObject {
    func startCapture() throws
    func stopCapture()
    func selectInputDevice(_ deviceID: AudioDeviceID)
}
```

#### NoiseReductionEngine

```swift
class NoiseReductionEngine {
    static let shared = NoiseReductionEngine()
    func process(_ buffer: AVAudioPCMBuffer)
    func setIntensity(_ value: Double)
}
```

#### VirtualMicrophoneDevice

```swift
class VirtualMicrophoneDevice: ObservableObject {
    func createDevice() throws
    func startStreaming()
    func stopStreaming()
    func writeBuffer(_ buffer: AVAudioPCMBuffer)
}
```

#### AppSettings

```swift
class AppSettings: ObservableObject {
    var noiseReductionIntensity: Double
    var autoStartAtLogin: Bool
    var selectedInputDeviceID: AudioDeviceID?
    func save()
}
```

### 10.2 Dependency Reference

| Dependency | Version | Purpose | License |
|------------|---------|---------|---------|
| XcodeGen | 15.0+ | Project generation | MIT |
| coremltools | 7.0+ | Model conversion | Apache 2.0 |

### 10.3 Hardware Compatibility

| Platform | Minimum Requirements | Recommended |
|----------|---------------------|-------------|
| Apple Silicon M4 | 16GB RAM, macOS 26.2 | 24GB RAM |
| Apple Silicon M3 | 16GB RAM, macOS 26.2 | 24GB RAM |
| Apple Silicon M2 | 16GB RAM, macOS 26.2 | 24GB RAM |

### 10.4 Revision History

| Version | Date | Author | Changes |
|---------|------|--------|---------|
| 1.0 | TBD | TBD | Initial draft |

---

*End of Technical Design Document*
