import SwiftUI
import AVFoundation
import Accelerate

struct MenuBarView: View {
    @EnvironmentObject private var audioEngine: AudioCaptureEngine
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var virtualDevice: VirtualMicrophoneDevice
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Status Section
            statusSection
                .padding()
            
            Divider()
            
            // Quick Controls
            quickControlsSection
                .padding()
            
            Divider()
            
            // Noise Suppression Mode Selector
            modeSection
                .padding()
            
            Divider()
            
            // Intensity Slider
            intensitySection
                .padding()
            
            Divider()
            
            // Input Device Quick Switcher
            deviceSection
                .padding()
            
            Divider()
            
            // Output Device Quick Switcher
            outputDeviceSection
                .padding()
            
            Divider()
            
            // Quit Action
            quitSection
                .padding()
        }
        .frame(width: 280)
    }
    
    // MARK: - Status Section
    
    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
            Circle()
                .fill(statusColor)
                .frame(width: 12, height: 12)
            
            Text(statusText)
                .font(.title3)
                .fontWeight(.bold)
        }
        
        HStack(spacing: 12) {
            Image(systemName: "waveform")
                .foregroundColor(.secondary)
                .font(.body)
            Text("\(String(format: "%.0f", audioEngine.inputLevel * 100))%")
                .font(.body)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
            
            Spacer()
            
            Image(systemName: "clock")
                .foregroundColor(.secondary)
                .font(.body)
            Text("Real-time")
                .font(.body)
                .foregroundColor(.secondary)
        }
        }
    }
    
    private var statusColor: Color {
        audioEngine.isCapturing && virtualDevice.isStreaming ? .green :
        audioEngine.isCapturing || virtualDevice.isStreaming ? .yellow : .red
    }
    
    private var statusText: String {
        audioEngine.isCapturing && virtualDevice.isStreaming ? "Active" :
        audioEngine.isCapturing ? "Capturing" :
        virtualDevice.isStreaming ? "Ready" : "Stopped"
    }
    
    // MARK: - Quick Controls Section
    
    private var quickControlsSection: some View {
        HStack(spacing: 12) {
            Button(action: toggleAudio) {
                HStack {
                    Image(systemName: audioEngine.isCapturing ? "stop.fill" : "play.fill")
                    Text(audioEngine.isCapturing ? "Stop" : "Start")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(audioEngine.isCapturing ? Color.red : Color.green)
                .foregroundColor(.white)
                .cornerRadius(6)
            }
            .buttonStyle(PlainButtonStyle())
            
            Button(action: { settings.enableBypass.toggle() }) {
                Image(systemName: settings.enableBypass ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(width: 36, height: 36)
                    .background(settings.enableBypass ? Color.orange.opacity(0.2) : Color.green.opacity(0.2))
                    .foregroundColor(settings.enableBypass ? .orange : .green)
                    .cornerRadius(6)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }
    
    // MARK: - Mode Section
    
    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "waveform.path")
                    .foregroundColor(.secondary)
                    .font(.body)
                Text("Noise Suppression Mode")
                    .font(.body)
                    .fontWeight(.semibold)
            }
            
            Menu {
                ForEach(NoiseSuppressionMode.allCases, id: \.self) { mode in
                    Button(action: {
                        settings.noiseSuppressionMode = mode
                    }) {
                        HStack {
                            Text(mode.displayName)
                            if settings.noiseSuppressionMode == mode {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack {
                    Text(settings.noiseSuppressionMode.displayName)
                        .font(.body)
                        .fontWeight(.medium)
                        .foregroundColor(.primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(6)
            }
            
            Text(settings.noiseSuppressionMode.description)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
    
    // MARK: - Intensity Section
    
    private var intensitySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "slider.horizontal.3")
                    .foregroundColor(.secondary)
                    .font(.body)
                Text("Intensity")
                    .font(.body)
                    .fontWeight(.semibold)
                Spacer()
                Text("\(Int(settings.noiseReductionIntensity * 100))%")
                    .font(.body)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
            }
            
            Slider(value: $settings.noiseReductionIntensity, in: 0...1, step: 0.05)
                .accentColor(.blue)
        }
    }
    
    // MARK: - Device Section
    
    private var deviceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "mic")
                    .foregroundColor(.secondary)
                    .font(.body)
                Text("Input Device")
                    .font(.body)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: { settings.refreshDevices() }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.body)
                        .foregroundColor(.blue)
                }
                .buttonStyle(PlainButtonStyle())
            }
            
            if settings.availableDevices.isEmpty {
                Text("No devices found")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Menu {
                    ForEach(settings.availableDevices) { device in
                        Button(action: { settings.selectedInputDeviceID = device.id }) {
                            HStack {
                                Text(device.name)
                                    .font(.body)
                                if device.id == settings.selectedInputDeviceID {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(selectedDeviceName)
                            .font(.body)
                            .fontWeight(.medium)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption)
                    }
                }
                .menuStyle(BorderlessButtonMenuStyle())
            }
        }
    }
    
    private var selectedDeviceName: String {
        guard let selectedID = settings.selectedInputDeviceID,
              let device = settings.availableDevices.first(where: { $0.id == selectedID }) else {
            return "Default Device"
        }
        return device.name
    }
    
    // MARK: - Output Device Section
    
    private var outputDeviceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "speaker.wave.2")
                    .foregroundColor(.secondary)
                    .font(.body)
                Text("Output Device")
                    .font(.body)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: { settings.refreshOutputDevices() }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.body)
                        .foregroundColor(.blue)
                }
                .buttonStyle(PlainButtonStyle())
            }
            
            if settings.availableOutputDevices.isEmpty {
                Text("No devices found")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Menu {
                    ForEach(settings.availableOutputDevices) { device in
                        Button(action: { settings.selectedOutputDeviceID = device.id }) {
                            HStack {
                                Text(device.name)
                                    .font(.body)
                                if device.id == settings.selectedOutputDeviceID {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(selectedOutputDeviceName)
                            .font(.body)
                            .fontWeight(.medium)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption)
                    }
                }
                .menuStyle(BorderlessButtonMenuStyle())
            }
        }
    }
    
    private var selectedOutputDeviceName: String {
        guard let selectedID = settings.selectedOutputDeviceID,
              let device = settings.availableOutputDevices.first(where: { $0.id == selectedID }) else {
            return "Default Output"
        }
        return device.name
    }
    
    // MARK: - Quit Section
    
    private var quitSection: some View {
        Button(action: quitApp) {
            HStack {
                Image(systemName: "xmark.circle")
                Text("Quit")
            }
            .font(.body)
            .fontWeight(.medium)
        }
        .buttonStyle(PlainButtonStyle())
    }
    
    // MARK: - Actions
    
    private func toggleAudio() {
        if audioEngine.isCapturing {
            audioEngine.stopCapture()
            virtualDevice.stopStreaming()
            AudioCaptureEngine.shared.onAudioBuffer = nil
        } else {
            do {
                try VirtualMicrophoneDevice.shared.createDevice()
                try VirtualMicrophoneDevice.shared.startStreaming()
                try audioEngine.startCapture()
                
                // Set up audio buffer callback - this should route audio to output
                setupAudioPipeline()
            } catch {
                print("Failed to start audio: \(error)")
            }
        }
    }
    
    private func setupAudioPipeline() {
        // Use standard sample rate - matches the engine configuration
        let sampleRate: Double = 48000
        
        // Capture reference to settings to get current value during playback
        let settings = AppSettings.shared
        
        // Process audio on a dedicated queue for lower latency
        AudioCaptureEngine.shared.onAudioBuffer = { buffer, frameCount in
            
            // Process audio through noise reduction or mute (bypass = mute)
            let processed: [Float]?
            
            // When bypass is enabled, we mute the audio (silence)
            if settings.enableBypass {
                processed = nil  // This will create silence
            } else {
                processed = NoiseReductionEngine.shared.process(buffer, frameCount: frameCount)
            }
            
            // Create mono buffer matching the player node format
            guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
                print("Failed to create audio format")
                return
            }
            
            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
                print("Failed to create output buffer")
                return
            }
            
            outputBuffer.frameLength = frameCount
            
            // When bypass is enabled, skip writing to virtual microphone (mute output)
            if settings.enableBypass {
                return  // Don't write anything - mute the output
            }
            
            // Use processed audio if available, otherwise pass through original
            if let processed = processed, processed.count == Int(frameCount) {
                // Fast buffer copy using memcpy - only if sizes match
                if let channelData = outputBuffer.floatChannelData?[0] {
                    _ = processed.withUnsafeBufferPointer { processedBuffer in
                        memcpy(channelData, processedBuffer.baseAddress!, Int(frameCount) * MemoryLayout<Float>.size)
                    }
                }
            } else {
                // RNNoise buffering, or size mismatch - pass through original
                if let channelData = outputBuffer.floatChannelData?[0] {
                    memcpy(channelData, buffer, Int(frameCount) * MemoryLayout<Float>.size)
                }
            }
            
            do {
                try VirtualMicrophoneDevice.shared.writeBuffer(outputBuffer)
            } catch {
                print("Write buffer error: \(error.localizedDescription)")
                // If write fails, try to restart streaming
                if !VirtualMicrophoneDevice.shared.isStreaming {
                    do {
                        try VirtualMicrophoneDevice.shared.startStreaming()
                    } catch {
                        print("Failed to restart streaming: \(error.localizedDescription)")
                    }
                }
            }
        }
    }
    
    private func quitApp() {
        AudioCaptureEngine.shared.stopCapture()
        VirtualMicrophoneDevice.shared.destroyDevice()
        NSApp.terminate(nil)
    }
}

// MARK: - Preview

#Preview {
    MenuBarView()
        .environmentObject(AudioCaptureEngine.shared)
        .environmentObject(AppSettings.shared)
        .environmentObject(VirtualMicrophoneDevice.shared)
}
