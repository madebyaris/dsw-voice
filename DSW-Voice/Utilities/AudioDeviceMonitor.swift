import Foundation
import AudioToolbox

class AudioDeviceMonitor {
    static let shared = AudioDeviceMonitor()
    
    private var isMonitoring = false
    private var listenerProc: AudioObjectPropertyListenerProc?
    
    private init() {}
    
    func startMonitoring(onChange: @escaping () -> Void) {
        guard !isMonitoring else { return }
        
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        listenerProc = { inObjectID, inNumberAddresses, inAddresses, inClientData in
            guard let callback = inClientData?.assumingMemoryBound(to: (() -> Void).self).pointee else {
                return noErr
            }
            
            DispatchQueue.main.async {
                callback()
            }
            
            return noErr
        }
        
        let callbackPointer = UnsafeMutablePointer<() -> Void>.allocate(capacity: 1)
        callbackPointer.initialize(to: onChange)
        
        AudioObjectAddPropertyListener(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            listenerProc!,
            callbackPointer
        )
        
        isMonitoring = true
    }
    
    func stopMonitoring() {
        guard isMonitoring else { return }
        
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        if let proc = listenerProc {
            AudioObjectRemovePropertyListener(
                AudioObjectID(kAudioObjectSystemObject),
                &propertyAddress,
                proc,
                nil
            )
        }
        
        isMonitoring = false
    }
}
