import SwiftUI
import AVFoundation

class ContentViewModel: ObservableObject {
    @Published var isProcessing = false
    @Published var errorMessage: String?
    
    func initialize() {
        Task {
            let granted = await AudioCaptureEngine.shared.requestPermission()
            if granted {
                await MainActor.run {
                    startAudio()
                }
            } else {
                await MainActor.run {
                    errorMessage = "Microphone permission denied. Please grant access in System Settings."
                }
            }
        }
    }
    
    func startAudio() {
        do {
            try VirtualMicrophoneDevice.shared.createDevice()
            try VirtualMicrophoneDevice.shared.startStreaming()
            try AudioCaptureEngine.shared.startCapture()
            isProcessing = true
            errorMessage = nil
            
            AudioCaptureEngine.shared.onAudioBuffer = { [weak self] buffer, frameCount in
                self?.processAudio(buffer, frameCount: frameCount)
            }
        } catch {
            errorMessage = "Failed to start: \(error.localizedDescription)"
            isProcessing = false
        }
    }
    
    func stopAudio() {
        AudioCaptureEngine.shared.stopCapture()
        VirtualMicrophoneDevice.shared.stopStreaming()
        isProcessing = false
    }
    
    private func processAudio(_ buffer: UnsafePointer<Float>, frameCount: AVAudioFrameCount) {
        guard !AppSettings.shared.enableBypass else {
            // Pass through without processing
            passThrough(buffer, frameCount: frameCount)
            return
        }
        
        if let processed = NoiseReductionEngine.shared.process(buffer, frameCount: frameCount) {
            let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
            let outputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
            outputBuffer.frameLength = frameCount
            
            if let channelData = outputBuffer.floatChannelData?[0] {
                for i in 0..<Int(frameCount) {
                    channelData[i] = processed[i]
                }
            }
            
            do {
                try VirtualMicrophoneDevice.shared.writeBuffer(outputBuffer)
            } catch {
                print("Write error: \(error)")
            }
        }
    }
    
    private func passThrough(_ buffer: UnsafePointer<Float>, frameCount: AVAudioFrameCount) {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let outputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        outputBuffer.frameLength = frameCount
        
        if let channelData = outputBuffer.floatChannelData?[0] {
            for i in 0..<Int(frameCount) {
                channelData[i] = buffer[i]
            }
        }
        
        do {
            try VirtualMicrophoneDevice.shared.writeBuffer(outputBuffer)
        } catch {
            print("Pass-through write error: \(error)")
        }
    }
}

struct ContentView: View {
    @StateObject private var viewModel = ContentViewModel()
    @EnvironmentObject private var audioEngine: AudioCaptureEngine
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var virtualDevice: VirtualMicrophoneDevice
    
    var body: some View {
        VStack(spacing: 0) {
            StatusHeaderView()
                .padding()
            
            Divider()
            
            AudioVisualizationView()
                .frame(height: 150)
                .padding()
            
            Divider()
            
            ControlsView()
                .padding()
            
            Spacer()
            
            DeviceSelectionView()
                .padding()
        }
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear {
            viewModel.initialize()
        }
        .alert("Error", isPresented: .constant(viewModel.errorMessage != nil)) {
            Button("OK") {
                viewModel.errorMessage = nil
            }
        } message: {
            if let error = viewModel.errorMessage {
                Text(error)
            }
        }
    }
}

// MARK: - Status Header View

struct StatusHeaderView: View {
    @EnvironmentObject private var audioEngine: AudioCaptureEngine
    @EnvironmentObject private var virtualDevice: VirtualMicrophoneDevice
    
    var body: some View {
        HStack {
            Circle()
                .fill(statusColor)
                .frame(width: 12, height: 12)
            
            Text(statusText)
                .font(.largeTitle)
                .fontWeight(.bold)
                .foregroundColor(.primary)
            
            Spacer()
            
            HStack(spacing: 4) {
                Image(systemName: "mic.fill")
                    .foregroundColor(.secondary)
                Text("Virtual Mic: \(virtualDevice.deviceName)")
                    .font(.body)
                    .foregroundColor(.secondary)
            }
            
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .foregroundColor(.secondary)
                    Text("Real-time Processing")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
        }
    }
    
    private var statusColor: Color {
        audioEngine.isCapturing && virtualDevice.isStreaming ? .green :
        audioEngine.isCapturing ? .yellow : .red
    }
    
    private var statusText: String {
        if audioEngine.isCapturing && virtualDevice.isStreaming {
            return "Active - Processing Audio"
        } else if audioEngine.isCapturing {
            return "Capturing"
        } else if virtualDevice.isStreaming {
            return "Ready"
        } else {
            return "Stopped"
        }
    }
}

// MARK: - Audio Visualization View

struct AudioVisualizationView: View {
    @EnvironmentObject private var audioEngine: AudioCaptureEngine
    
    var body: some View {
        HStack(spacing: 20) {
            VStack {
                Text("Input")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                
                WaveformView(data: audioEngine.inputLevelHistory)
                    .frame(height: 100)
                    .background(Color(NSColor.textBackgroundColor))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.3), lineWidth: 1))
                
                HStack {
                Text("Level:")
                    .font(.headline)
                    .foregroundColor(.secondary)
                    ProgressView(value: Double(audioEngine.inputLevel))
                        .progressViewStyle(LinearProgressViewStyle(tint: levelColor))
                        .frame(width: 120)
                }
            }
            
            VStack {
                Text("Output")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                
                WaveformView(data: audioEngine.inputLevelHistory)
                    .frame(height: 100)
                    .background(Color(NSColor.textBackgroundColor))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.3), lineWidth: 1))
                
                Text("Processed")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal)
    }
    
    private var levelColor: Color {
        audioEngine.inputLevel > 0.8 ? .red : audioEngine.inputLevel > 0.6 ? .yellow : .green
    }
}

// MARK: - Waveform View

struct WaveformView: View {
    let data: [Float]
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.clear
                HStack(alignment: .center, spacing: 1) {
                    ForEach(Array(data.enumerated()), id: \.offset) { _, value in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color(red: CGFloat(value), green: 0.5, blue: 1.0 - CGFloat(value)))
                            .frame(width: barWidth(for: geometry.size.width), height: CGFloat(value) * geometry.size.height * 0.9)
                    }
                }
                .frame(height: geometry.size.height)
            }
        }
    }
    
    private func barWidth(for totalWidth: CGFloat) -> CGFloat {
        guard !data.isEmpty else { return 2 }
        let barCount = CGFloat(min(data.count, 100))
        return max(1, (totalWidth - (barCount - 1)) / barCount)
    }
}

// MARK: - Controls View

struct ControlsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var audioEngine: AudioCaptureEngine
    @EnvironmentObject private var virtualDevice: VirtualMicrophoneDevice
    
    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "waveform.path.ecg")
                        .foregroundColor(.secondary)
                        .font(.title2)
                    Text("Noise Reduction Intensity")
                        .font(.title2)
                        .fontWeight(.bold)
                    Spacer()
                    Text("\(Int(settings.noiseReductionIntensity * 100))%")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.secondary)
                }
                Slider(value: $settings.noiseReductionIntensity, in: 0...1, step: 0.05).accentColor(.blue)
            }
            
            HStack(spacing: 16) {
                Button(action: { settings.enableBypass.toggle() }) {
                    HStack {
                        Image(systemName: settings.enableBypass ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        Text(settings.enableBypass ? "Bypassed" : "Processing")
                    }
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(settings.enableBypass ? Color.orange : Color.green)
                    .foregroundColor(.white).cornerRadius(8)
                }
                
                Button(action: toggleAudio) {
                    HStack {
                        Image(systemName: audioEngine.isCapturing ? "stop.fill" : "play.fill")
                        Text(audioEngine.isCapturing ? "Stop" : "Start")
                    }
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(audioEngine.isCapturing ? Color.red : Color.blue)
                    .foregroundColor(.white).cornerRadius(8)
                }
                
                Spacer()
            }
        }
        .padding(.horizontal)
    }
    
    private func toggleAudio() {
        if audioEngine.isCapturing {
            audioEngine.stopCapture()
            virtualDevice.stopStreaming()
        } else {
            do {
                try VirtualMicrophoneDevice.shared.createDevice()
                try VirtualMicrophoneDevice.shared.startStreaming()
                try audioEngine.startCapture()
            } catch {
                print("Failed to start: \(error)")
            }
        }
    }
}

// MARK: - Device Selection View

struct DeviceSelectionView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var isExpanded = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: { isExpanded.toggle() }) {
                HStack {
                    Image(systemName: "hifispeaker")
                        .foregroundColor(.secondary)
                        .font(.title3)
                    Text("Input Device")
                        .font(.title3)
                        .fontWeight(.semibold)
                    Spacer()
                    Text(selectedDeviceName)
                        .font(.title3)
                        .foregroundColor(.secondary)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .foregroundColor(.secondary)
                }
            }
            .buttonStyle(PlainButtonStyle())
            
            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    if settings.availableDevices.isEmpty {
                        HStack {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundColor(.orange)
                            Text("No devices found. Click to refresh.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                        .padding(.leading, 16)
                        .onTapGesture {
                            settings.refreshDevices()
                        }
                    } else {
                        ForEach(settings.availableDevices) { device in
                            Button(action: { settings.selectedInputDeviceID = device.id }) {
                                HStack {
                                    Image(systemName: "mic.fill").foregroundColor(.secondary)
                                    Text(device.name).font(.caption)
                                    Spacer()
                                    if device.id == settings.selectedInputDeviceID {
                                        Image(systemName: "checkmark").foregroundColor(.blue)
                                    }
                                }
                                .padding(.vertical, 4).padding(.leading, 16)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal)
    }
    
    private var selectedDeviceName: String {
        guard let selectedID = settings.selectedInputDeviceID,
              let device = settings.availableDevices.first(where: { $0.id == selectedID }) else {
            return "Default Device"
        }
        return device.name
    }
}

// MARK: - Preview

#Preview {
    let audioEngine = AudioCaptureEngine.shared
    let settings = AppSettings.shared
    let virtualDevice = VirtualMicrophoneDevice.shared
    
    return ContentView()
        .frame(width: 700, height: 500)
        .environmentObject(audioEngine)
        .environmentObject(settings)
        .environmentObject(virtualDevice)
}
