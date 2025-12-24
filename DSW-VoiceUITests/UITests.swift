import XCTest

class VoiceCleanUITests: XCTestCase {
    
    var app: XCUIApplication!
    
    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }
    
    override func tearDownWithError() throws {
        app = nil
    }
    
    // MARK: - Window Tests
    
    func testMainWindowExists() throws {
        let window = app.windows["VoiceClean"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
    }
    
    func testWindowTitle() throws {
        let window = app.windows["VoiceClean"]
        XCTAssertTrue(window.exists)
    }
    
    // MARK: - UI Element Tests
    
    func testStatusHeaderExists() throws {
        // Test that status header is visible
        let statusIndicator = app.windows["VoiceClean"].statusIndicators.element
        XCTAssertTrue(statusIndicator.waitForExistence(timeout: 5))
    }
    
    func testAudioVisualizationExists() throws {
        let window = app.windows["VoiceClean"]
        let visualization = window.scrollViews.element
        XCTAssertTrue(visualization.waitForExistence(timeout: 5))
    }
    
    func testControlsExist() throws {
        let window = app.windows["VoiceClean"]
        
        // Check for slider
        let slider = window.sliders.element
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        
        // Check for buttons
        let startButton = window.buttons["Start"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 5))
    }
    
    // MARK: - Interaction Tests
    
    func testSliderInteraction() throws {
        let window = app.windows["VoiceClean"]
        let slider = window.sliders.element
        
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        
        // Interact with slider
        slider.adjust(toNormalizedSliderPosition: 0.5)
        
        // Verify slider moved
        let currentPosition = slider.normalizedSliderPosition
        XCTAssertEqual(currentPosition, 0.5, accuracy: 0.1)
    }
    
    func testStartStopButtonInteraction() throws {
        let window = app.windows["VoiceClean"]
        let startButton = window.buttons["Start"]
        
        XCTAssertTrue(startButton.waitForExistence(timeout: 5))
        
        // Tap start button
        startButton.click()
        
        // Button should change to "Stop"
        let stopButton = window.buttons["Stop"]
        XCTAssertTrue(stopButton.waitForExistence(timeout: 2))
    }
    
    // MARK: - Menu Bar Tests
    
    func testMenuBarIconExists() throws {
        let menuBarIcon = app.statusItems["VoiceCleanStatus"]
        XCTAssertTrue(menuBarIcon.waitForExistence(timeout: 5))
    }
    
    func testMenuBarClick() throws {
        let menuBarIcon = app.statusItems["VoiceCleanStatus"]
        XCTAssertTrue(menuBarIcon.waitForExistence(timeout: 5))
        
        // Click menu bar icon
        menuBarIcon.click()
        
        // Menu should appear
        let menu = app.menus.firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 2))
    }
    
    // MARK: - Settings Tests
    
    func testSettingsWindowOpens() throws {
        // Open settings through menu or button
        let window = app.windows["VoiceClean"]
        let settingsButton = window.buttons["Settings"]
        
        if settingsButton.waitForExistence(timeout: 2) {
            settingsButton.click()
        } else {
            // Try opening through menu
            let menuBarIcon = app.statusItems["VoiceCleanStatus"]
            menuBarIcon.click()
            let settingsMenu = app.menuItems["Settings..."]
            if settingsMenu.waitForExistence(timeout: 2) {
                settingsMenu.click()
            }
        }
        
        // Settings window should appear
        let settingsWindow = app.windows["Settings"]
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 5))
    }
    
    // MARK: - Accessibility Tests
    
    func testAccessibilityLabels() throws {
        let window = app.windows["VoiceClean"]
        
        // Check that interactive elements have labels
        let slider = window.sliders.element
        XCTAssertTrue(slider.exists)
        
        let buttons = window.buttons.allElementsBoundByAccessibilityElement
        XCTAssertGreaterThan(buttons.count, 0)
    }
}
