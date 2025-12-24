import XCTest
@testable import VoiceClean

class SettingsTests: XCTestCase {
    
    var settings: AppSettings!
    
    override func setUp() {
        super.setUp()
        settings = AppSettings.shared
    }
    
    override func tearDown() {
        super.tearDown()
    }
    
    // MARK: - Intensity Tests
    
    func testDefaultIntensity() {
        XCTAssertEqual(settings.noiseReductionIntensity, 0.7, accuracy: 0.01)
    }
    
    func testIntensityRange() {
        settings.noiseReductionIntensity = 0.0
        XCTAssertEqual(settings.noiseReductionIntensity, 0.0)
        
        settings.noiseReductionIntensity = 0.5
        XCTAssertEqual(settings.noiseReductionIntensity, 0.5)
        
        settings.noiseReductionIntensity = 1.0
        XCTAssertEqual(settings.noiseReductionIntensity, 1.0)
    }
    
    func testIntensityPersistence() {
        settings.noiseReductionIntensity = 0.8
        settings.save()
        
        // Create new instance to simulate app restart
        let newSettings = AppSettings.shared
        XCTAssertEqual(newSettings.noiseReductionIntensity, 0.8, accuracy: 0.01)
    }
    
    // MARK: - Auto Start Tests
    
    func testDefaultAutoStart() {
        XCTAssertFalse(settings.autoStartAtLogin)
    }
    
    func testAutoStartToggle() {
        settings.autoStartAtLogin = true
        XCTAssertTrue(settings.autoStartAtLogin)
        
        settings.autoStartAtLogin = false
        XCTAssertFalse(settings.autoStartAtLogin)
    }
    
    // MARK: - Bypass Tests
    
    func testDefaultBypass() {
        XCTAssertFalse(settings.enableBypass)
    }
    
    func testBypassToggle() {
        settings.enableBypass = true
        XCTAssertTrue(settings.enableBypass)
        
        settings.enableBypass = false
        XCTAssertFalse(settings.enableBypass)
    }
    
    // MARK: - Notification Tests
    
    func testDefaultNotifications() {
        XCTAssertTrue(settings.showNotifications)
    }
    
    func testNotificationToggle() {
        settings.showNotifications = false
        XCTAssertFalse(settings.showNotifications)
        
        settings.showNotifications = true
        XCTAssertTrue(settings.showNotifications)
    }
    
    // MARK: - Reset Tests
    
    func testResetToDefaults() {
        // Modify all settings
        settings.noiseReductionIntensity = 0.2
        settings.autoStartAtLogin = true
        settings.showNotifications = false
        settings.enableBypass = true
        
        // Reset
        settings.resetToDefaults()
        
        // Verify defaults
        XCTAssertEqual(settings.noiseReductionIntensity, 0.7, accuracy: 0.01)
        XCTAssertFalse(settings.autoStartAtLogin)
        XCTAssertTrue(settings.showNotifications)
        XCTAssertFalse(settings.enableBypass)
    }
    
    // MARK: - Device List Tests
    
    func testGetAvailableInputDevices() {
        let devices = settings.getAvailableInputDevices()
        
        // Devices should have unique IDs and names
        let ids = devices.map { $0.id }
        let uniqueIDs = Set(ids)
        
        XCTAssertEqual(ids.count, uniqueIDs.count, "Device IDs should be unique")
        
        for device in devices {
            XCTAssertFalse(device.name.isEmpty, "Device name should not be empty")
        }
    }
    
    // MARK: - Device Selection Tests
    
    func testDeviceSelection() {
        let devices = settings.getAvailableInputDevices()
        
        if !devices.isEmpty {
            let firstDevice = devices[0]
            settings.selectedInputDeviceID = firstDevice.id
            XCTAssertEqual(settings.selectedInputDeviceID, firstDevice.id)
        }
    }
    
    func testDeviceSelectionPersistence() {
        let devices = settings.getAvailableInputDevices()
        
        if !devices.isEmpty {
            settings.selectedInputDeviceID = devices[0].id
            settings.save()
            
            // Create new instance
            let newSettings = AppSettings.shared
            XCTAssertEqual(newSettings.selectedInputDeviceID, devices[0].id)
        }
    }
}
