import SwiftUI

@main
struct VoiceCleanApp: App {
    @StateObject private var audioEngine = AudioCaptureEngine.shared
    @StateObject private var settings = AppSettings.shared
    @StateObject private var virtualDevice = VirtualMicrophoneDevice.shared
    
    init() {
        // Initialize core systems
        _ = NoiseReductionEngine.shared
        _ = virtualDevice
    }
    
    var body: some Scene {
        MenuBarExtra("VoiceCleanStatus", image: "logo") {
            MenuBarView()
                .environmentObject(audioEngine)
                .environmentObject(settings)
                .environmentObject(virtualDevice)
        }
        .menuBarExtraStyle(.window)
        
        Window("VoiceClean", id: "main") {
            ContentView()
                .frame(minWidth: 600, minHeight: 400)
                .environmentObject(audioEngine)
                .environmentObject(settings)
                .environmentObject(virtualDevice)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 700, height: 500)
        
        Settings {
            SettingsView()
                .frame(width: 500, height: 600)
                .environmentObject(settings)
                .environmentObject(audioEngine)
        }
    }
}
