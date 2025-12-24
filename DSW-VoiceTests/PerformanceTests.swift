import XCTest
@testable import VoiceClean

class PerformanceTests: XCTestCase {
    
    // MARK: - Latency Tests
    
    func testLatencyUnderLoad() {
        let engine = NoiseReductionEngine.shared
        var testData = [Float](repeating: 0.5, count: 512)
        
        measure {
            for _ in 0..<100 {
                _ = engine.process(&testData, frameCount: 512, presentationTime: AVAudioTime(sampleRate: 48000, frameCount: 0, atTimeStamp: nil)!)
            }
        }
        
        // Verify average latency is within acceptable range
        XCTAssertLessThan(engine.averageLatency, 0.02, "Average latency should be under 20ms")
    }
    
    // MARK: - Memory Usage Tests
    
    func testMemoryUsage() {
        let initialMemory = getMemoryUsage()
        let engine = NoiseReductionEngine.shared
        
        // Process some audio to warm up
        var testData = [Float](repeating: 0.5, count: 512)
        for _ in 0..<10 {
            _ = engine.process(&testData, frameCount: 512, presentationTime: AVAudioTime(sampleRate: 48000, frameCount: 0, atTimeStamp: nil)!)
        }
        
        let peakMemory = getPeakMemoryUsage()
        let memoryDelta = peakMemory - initialMemory
        
        // Memory usage should be reasonable (under 300MB delta)
        XCTAssertLessThan(memoryDelta, 300 * 1024 * 1024, "Memory usage should be under 300MB")
    }
    
    // MARK: - Long Duration Stability Tests
    
    func testLongDurationStability() {
        let engine = NoiseReductionEngine.shared
        var testData = [Float](repeating: 0.5, count: 512)
        let initialLatency = engine.averageLatency
        
        // Process audio for an extended period (simulated)
        for i in 0..<1000 {
            // Vary the input to simulate real usage
            for j in 0..<512 {
                testData[j] = Float.random(in: 0.3...0.7)
            }
            
            _ = engine.process(&testData, frameCount: 512, presentationTime: AVAudioTime(sampleRate: 48000, frameCount: 0, atTimeStamp: nil)!)
            
            // Check every 100 iterations
            if i % 100 == 0 {
                XCTAssertFalse(engine.averageLatency > initialLatency * 2, 
                              "Latency should not degrade significantly over time")
            }
        }
    }
    
    // MARK: - Concurrent Access Tests
    
    func testConcurrentProcessing() {
        let engine = NoiseReductionEngine.shared
        let queue = DispatchQueue(label: "test.concurrent", attributes: .concurrent)
        let group = DispatchGroup()
        
        var testData = [Float](repeating: 0.5, count: 512)
        
        for _ in 0..<10 {
            group.enter()
            queue.async {
                for _ in 0..<10 {
                    _ = engine.process(&testData, frameCount: 512, presentationTime: AVAudioTime(sampleRate: 48000, frameCount: 0, atTimeStamp: nil)!)
                }
                group.leave()
            }
        }
        
        group.wait()
        
        // Engine should still be functional after concurrent access
        XCTAssertTrue(engine.isLoaded)
    }
    
    // MARK: - Helper Methods
    
    private func getMemoryUsage() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        
        if result == KERN_SUCCESS {
            return info.resident_size
        }
        return 0
    }
    
    private func getPeakMemoryUsage() -> UInt64 {
        // In a real implementation, this would track peak memory over time
        return getMemoryUsage()
    }
}

// MARK: - Mach API Imports

import Foundation

private let mach_task_self_ = mach_task_self_
private let KERN_SUCCESS = 0
private let MACH_TASK_BASIC_INFO = 4

private struct mach_task_basic_info {
    var resident_size: UInt64 = 0
    var max_resident_size: UInt64 = 0
    var virtual_size: UInt64 = 0
    var idle_time: UInt64 = 0
    var total_user: UInt64 = 0
    var total_system: UInt64 = 0
    var threads_user: UInt64 = 0
    var threads_system: UInt64 = 0
}
