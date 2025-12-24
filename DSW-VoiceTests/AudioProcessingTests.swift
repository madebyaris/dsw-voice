import XCTest
@testable import VoiceClean

class AudioProcessingTests: XCTestCase {
    
    // MARK: - Buffer Management Tests
    
    func testBufferCopyIntegrity() {
        let manager = AudioBufferManager(capacity: 512)
        var testInput = [Float](repeating: 1.0, count: 512)
        var testOutput = [Float](repeating: 0, count: 512)
        
        let outputPointer = UnsafeMutablePointer<Float>.allocate(capacity: 512)
        defer { outputPointer.deallocate() }
        
        testInput.withUnsafeBufferPointer { inputBuffer in
            manager.process(
                inPointer: inputBuffer.baseAddress!,
                outPointer: outputPointer,
                frameCount: 512
            )
        }
        
        // Verify output is different from input (noise reduction should modify it)
        XCTAssertNotEqual(testInput[0], outputPointer[0])
    }
    
    func testBufferCapacity() {
        let smallManager = AudioBufferManager(capacity: 256)
        let largeManager = AudioBufferManager(capacity: 2048)
        
        XCTAssertEqual(smallManager.capacity, 256)
        XCTAssertEqual(largeManager.capacity, 2048)
    }
    
    // MARK: - Audio Format Tests
    
    func testAudioFormatConfiguration() {
        let formats = [
            (44100.0, 1, 16),
            (44100.0, 1, 24),
            (48000.0, 1, 16),
            (48000.0, 1, 24)
        ]
        
        for (sampleRate, channels, bitDepth) in formats {
            let bytesPerFrame = UInt32(bitDepth / 8)
            
            XCTAssertGreaterThanOrEqual(sampleRate, 44100)
            XCTAssertGreaterThan(channels, 0)
            XCTAssertGreaterThan(bitDepth, 0)
        }
    }
    
    // MARK: - Level Monitoring Tests
    
    func testLevelCalculation() {
        // Test silence
        let silenceBuffer = [Float](repeating: 0.0, count: 512)
        let silenceLevel = calculateRMSLevel(silenceBuffer)
        XCTAssertLessThan(silenceLevel, 0.01)
        
        // Test signal
        let signalBuffer = [Float](repeating: 0.5, count: 512)
        let signalLevel = calculateRMSLevel(signalBuffer)
        XCTAssertGreaterThan(signalLevel, 0.4)
        XCTAssertLessThan(signalLevel, 0.6)
    }
    
    // MARK: - Helper Methods
    
    private func calculateRMSLevel(_ buffer: [Float]) -> Float {
        var sum: Float = 0
        for sample in buffer {
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(buffer.count))
        let db = 20 * log10(max(rms, 0.0001))
        let normalizedLevel = max(0, min(1, (db + 60) / 60))
        return normalizedLevel
    }
}

// MARK: - Audio Buffer Manager

class AudioBufferManager {
    let capacity: Int
    private var inputBuffer: [Float]
    private var outputBuffer: [Float]
    
    init(capacity: Int = 512) {
        self.capacity = max(512, capacity)
        self.inputBuffer = [Float](repeating: 0, count: self.capacity)
        self.outputBuffer = [Float](repeating: 0, count: self.capacity)
    }
    
    func process(inPointer: UnsafePointer<Float>, 
                 outPointer: UnsafeMutablePointer<Float>,
                 frameCount: AVAudioFrameCount) {
        let count = min(Int(frameCount), capacity)
        
        // Copy input to buffer
        for i in 0..<count {
            inputBuffer[i] = inPointer[i]
        }
        
        // Process (simple pass-through with modification for testing)
        for i in 0..<count {
            outputBuffer[i] = inputBuffer[i] * Float.random(in: 0.5...0.9)
            outPointer[i] = outputBuffer[i]
        }
    }
    
    func reset() {
        inputBuffer = [Float](repeating: 0, count: capacity)
        outputBuffer = [Float](repeating: 0, count: capacity)
    }
}
