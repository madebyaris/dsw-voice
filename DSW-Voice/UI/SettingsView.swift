import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    
    @State private var showingResetConfirmation = false
    @State private var isRefreshing = false
    
    var body: some View {
        Form {
            // Audio Settings Section
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Noise Suppression Mode")
                            .font(.title3)
                            .fontWeight(.bold)
                        
                        Menu {
                            ForEach(NoiseSuppressionMode.allCases, id: \.self) { mode in
                                Button(action: {
                                    settings.noiseSuppressionMode = mode
                                }) {
                                    HStack {
                                        Text(mode.displayName)
                                        if settings.noiseSuppressionMode == mode {
                                            Spacer()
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
                                    .font(.body)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(6)
                        }
                        .frame(maxWidth: .infinity)
                        
                        Text(settings.noiseSuppressionMode.description)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    
                    Divider()
                    
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Intensity")
                            Spacer()
                            Text("\(Int(settings.noiseReductionIntensity * 100))%")
                                .foregroundColor(.secondary)
                        }
                        
                        Slider(value: $settings.noiseReductionIntensity, in: 0...1, step: 0.05)
                            .accentColor(.blue)
                    }
                    
                    Toggle("Enable Bypass", isOn: $settings.enableBypass)
                }
            } header: {
                Text("Audio Processing")
            } footer: {
                Text("Intensity controls how aggressively background noise is removed. Higher values may affect voice quality.")
            }
            
            // Device Section
            Section {
                if settings.availableDevices.isEmpty {
                    HStack {
                        Image(systemName: "mic.slash")
                            .foregroundColor(.secondary)
                            .font(.body)
                        Text("No input devices found")
                            .font(.body)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button(action: refreshDevices) {
                            Image(systemName: "arrow.clockwise")
                                .font(.body)
                                .foregroundColor(.blue)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                } else {
                    ForEach(settings.availableDevices) { device in
                        Button(action: { settings.selectedInputDeviceID = device.id }) {
                            HStack {
                                Image(systemName: "mic.fill")
                                    .foregroundColor(.secondary)
                                    .font(.body)
                                Text(device.name)
                                    .font(.body)
                                    .foregroundColor(.primary)
                                Spacer()
                                if device.id == settings.selectedInputDeviceID {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.blue)
                                }
                            }
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    
                    // Refresh button
                    Button(action: refreshDevices) {
                        HStack {
                            Image(systemName: isRefreshing ? "arrow.clockwise.circle.fill" : "arrow.clockwise")
                                .font(.body)
                                .foregroundColor(.blue)
                            Text("Refresh Devices")
                                .font(.body)
                                .foregroundColor(.blue)
                        }
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(isRefreshing)
                }
            } header: {
                HStack {
                    Text("Input Device")
                        .font(.title3)
                        .fontWeight(.bold)
                    Spacer()
                    Text("\(settings.availableDevices.count) found")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
            } footer: {
                Text("Select the microphone input to process. The cleaned audio will be available via the virtual microphone device.")
            }
            
            // Information Section
            Section {
                HStack {
                    Text("Version")
                        .font(.body)
                    Spacer()
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                
                HStack {
                    Text("Build")
                        .font(.body)
                    Spacer()
                    Text(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                
                HStack {
                    Text("Processing")
                        .font(.body)
                    Spacer()
                    Text("Real-time")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                
                if let error = settings.lastError {
                    HStack {
                        Text("Status")
                            .font(.body)
                        Spacer()
                        Text(error)
                            .font(.body)
                            .foregroundColor(.red)
                    }
                }
            } header: {
                Text("About")
                    .font(.title3)
                    .fontWeight(.bold)
            }
            
            // Actions Section
            Section {
                Button("Reset to Defaults", role: .destructive) {
                    showingResetConfirmation = true
                }
            }
        }
        .formStyle(GroupedFormStyle())
        .alert("Reset Settings", isPresented: $showingResetConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Reset", role: .destructive) {
                settings.resetToDefaults()
            }
        } message: {
            Text("This will reset all settings to their default values. This action cannot be undone.")
        }
    }
    
    private func refreshDevices() {
        isRefreshing = true
        settings.refreshDevices()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            isRefreshing = false
        }
    }
}

// MARK: - Preview

#Preview {
    SettingsView()
        .frame(width: 500, height: 600)
        .environmentObject(AppSettings.shared)
        .environmentObject(AudioCaptureEngine.shared)
}
