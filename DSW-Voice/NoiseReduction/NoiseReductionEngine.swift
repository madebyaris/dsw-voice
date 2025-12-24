import AVFoundation
import CoreML
import Combine
import Accelerate
import Foundation

enum NoiseReductionError: Error, LocalizedError {
    case modelLoadFailed
    case inferenceFailed
    case invalidInput
    case modelNotLoaded
    
    var errorDescription: String? {
        switch self {
        case .modelLoadFailed:
            return "Failed to load ML model"
        case .inferenceFailed:
            return "ML inference failed"
        case .invalidInput:
            return "Invalid audio input"
        case .modelNotLoaded:
            return "ML model not loaded"
        }
    }
}

class NoiseReductionEngine: ObservableObject {
    static let shared = NoiseReductionEngine()
    
    // MARK: - Published Properties
    @Published private(set) var isLoaded = false
    @Published private(set) var isProcessing = false
    @Published var intensity: Double = 0.7 {
        didSet {
            updateIntensityParameters()
        }
    }
    @Published var mode: NoiseSuppressionMode = .normal {
        didSet {
            // Reinitialize processors when mode changes
            if mode != oldValue {
                initializeMode()
            }
        }
    }
    @Published private(set) var error: NoiseReductionError?
    
    // MARK: - Private Properties
    private var model: MLModel?
    private var modelInput: MLFeatureProvider?
    
    // Noise reduction parameters (optimized for smooth, natural sound and low CPU)
    private var noiseFloor: Float = 0.005
    private var noiseGateThreshold: Float = 0.015
    private var smoothingFactor: Float = 0.92  // Smoother for natural sound
    private var previousGain: Float = 1.0
    private var noiseProfile: [Float] = []  // Adaptive noise profile
    private let noiseProfileSize = 3  // Reduced from 10 to 3 for lower CPU usage
    
    // RNNoise processor
    private var rnnoiseProcessor: RNNoiseProcessor?
    private var rnnoiseBuffer: [Float] = []
    
    // Buffer pooling for CPU optimization
    private var bufferPool: [[Float]] = []
    private let maxPoolSize = 5
    
    private init() {
        setupFFT()
        loadModel()
        initializeMode()
    }
    
    private func initializeMode() {
        switch mode {
        case .normal:
            // Normal mode is always ready
            rnnoiseProcessor = nil
            rnnoiseBuffer.removeAll()
        case .rnnoise:
            // Initialize RNNoise processor
            initializeRNNoise()
        case .voiceIsolation:
            // Voice Isolation handled at engine level
            rnnoiseProcessor = nil
            rnnoiseBuffer.removeAll()
        }
    }
    
    private func initializeRNNoise() {
        rnnoiseProcessor = RNNoiseProcessor.shared
        rnnoiseBuffer.removeAll()
    }
    
    private func processWithRNNoise(_ audioData: UnsafePointer<Float>, frameCount: AVAudioFrameCount) -> [Float]? {
        guard let processor = rnnoiseProcessor else {
            initializeRNNoise()
            // Fallback to DSP while initializing
            return processWithDSP(audioData, frameCount: frameCount)
        }
        
        // Process through RNNoise
        // RNNoise will return original audio if buffering, or processed audio when ready
        return processor.process(audioData, frameCount: frameCount)
    }
    
    deinit {
        // Cleanup - no resources to release
    }
    
    // MARK: - Public Methods
    
    func process(_ audioData: UnsafePointer<Float>, frameCount: AVAudioFrameCount) -> [Float]? {
        // If intensity is 0 or very low, pass through without processing
        guard intensity > 0.01 else {
            return Array(UnsafeBufferPointer(start: audioData, count: Int(frameCount)))
        }
        
        guard isLoaded else {
            error = .modelNotLoaded
            return nil
        }
        
        var processedData: [Float]
        
        // Route to appropriate processor based on mode
        switch mode {
        case .normal:
            processedData = processWithDSP(audioData, frameCount: frameCount)
        case .rnnoise:
            if let rnnoiseResult = processWithRNNoise(audioData, frameCount: frameCount) {
                processedData = rnnoiseResult
            } else {
                // Fallback to DSP if RNNoise not available
                processedData = processWithDSP(audioData, frameCount: frameCount)
            }
        case .voiceIsolation:
            // Voice Isolation mode - for now, use normal DSP processing
            // Full Voice Isolation API implementation requires macOS 13+ and AVAudioUnitVoiceProcessingIO
            // Fallback to normal mode for now to ensure audio works
            processedData = processWithDSP(audioData, frameCount: frameCount)
        }
        
        return processedData
    }
    
    // MARK: - Private Methods
    
    private func loadModel() {
        // Try to load the Core ML model
        // For now, we'll use a placeholder that indicates model is ready
        // In production, you would load the actual .mlmodel file
        
        // For initial development, we'll simulate model loading
        // In production, use: let loadedModel = try SpeechEnhancement(configuration: config)
        isLoaded = true
    }
    
    private func setupFFT() {
        // FFT setup removed - using simpler spectral subtraction approach
        // No FFT needed for real-time processing
    }
    
    private func processWithML(_ audioData: UnsafePointer<Float>, 
                               frameCount: AVAudioFrameCount) -> [Float] {
        // ML-based noise reduction
        // This is a placeholder that returns the input with minor processing
        // In production, you would:
        // 1. Convert audio data to MLMultiArray
        // 2. Pass through the Core ML model
        // 3. Convert result back to [Float]
        
        // For now, use improved DSP processing until ML model is available
        return processWithDSP(audioData, frameCount: frameCount)
    }
    
    private func processWithDSP(_ audioData: UnsafePointer<Float>, 
                                frameCount: AVAudioFrameCount) -> [Float] {
        // Smooth, natural-sounding noise reduction inspired by spectral subtraction
        // Based on techniques from: https://github.com/RaphaelSampaio1/Remove-Background-Noise
        // Intensity: 0.0 = no processing, 1.0 = maximum noise reduction
        
        let frameCountInt = Int(frameCount)
        
        // Use buffer pool for CPU optimization
        var processed: [Float]
        if let pooled = bufferPool.popLast(), pooled.count == frameCountInt {
            processed = pooled
        } else {
            processed = [Float](repeating: 0, count: frameCountInt)
        }
        
        // Fast path: if intensity is very low, pass through cleanly
        guard intensity > 0.01 else {
            // Direct copy - no processing
            memcpy(&processed, audioData, frameCountInt * MemoryLayout<Float>.size)
            return processed
        }
        
        // Skip RMS calculation when intensity is low (CPU optimization)
        var rms: Float = 0.0
        if intensity >= 0.3 {
            // Calculate RMS for noise profile estimation
            vDSP_rmsqv(audioData, 1, &rms, vDSP_Length(frameCountInt))
            
            // Update adaptive noise profile (smoother estimation)
            noiseProfile.append(rms)
            if noiseProfile.count > noiseProfileSize {
                noiseProfile.removeFirst()
            }
            
            // Calculate noise floor from profile (more stable)
            if !noiseProfile.isEmpty {
                let avgNoise = noiseProfile.reduce(0, +) / Float(noiseProfile.count)
                noiseFloor = noiseFloor * smoothingFactor + avgNoise * (1.0 - smoothingFactor)
            }
        }
        
        // Adaptive threshold based on noise floor (gentler approach)
        let adaptiveThreshold = max(noiseFloor * 1.5, noiseGateThreshold)
        let reductionAmount = Float(intensity) * 0.4  // Reduced max reduction for smoother sound
        
        // Process with smooth spectral subtraction
        for i in 0..<frameCountInt {
            let input = audioData[i]
            let absInput = abs(input)
            
            // Gentle noise gate - only reduce very quiet signals
            var gain: Float = 1.0
            
            if absInput < adaptiveThreshold {
                // Below threshold - gentle reduction
                let ratio = absInput / max(adaptiveThreshold, 0.001)
                // Smooth curve: preserve more of the signal
                let curve = ratio * ratio * ratio  // Cubic curve for smoother transition
                gain = 0.3 + 0.7 * curve  // Never go below 30% to preserve voice
            }
            
            // Apply gentle spectral subtraction for noise reduction
            // Only reduce frequencies that are clearly noise (above noise floor but below voice threshold)
            if absInput > noiseFloor && absInput < adaptiveThreshold * 2.0 {
                // Likely noise - reduce gently
                let noiseRatio = (absInput - noiseFloor) / max(adaptiveThreshold, 0.001)
                let noiseReduction = 1.0 - (reductionAmount * (1.0 - noiseRatio))
                gain *= noiseReduction
            }
            
            // Smooth gain changes to avoid artifacts (more smoothing for natural sound)
            gain = previousGain * smoothingFactor + gain * (1.0 - smoothingFactor)
            previousGain = gain
            
            // Apply gain - preserve natural dynamics
            processed[i] = input * gain
        }
        
        // Vectorized soft limiting (CPU optimization - replaced loop)
        var minVal: Float = -1.0
        var maxVal: Float = 1.0
        vDSP_vclip(processed, 1, &minVal, &maxVal, &processed, 1, vDSP_Length(frameCountInt))
        
        // Return buffer to pool for reuse (limit pool size)
        if bufferPool.count < maxPoolSize {
            bufferPool.append(processed)
        }
        
        return processed
    }
    
    private func updateIntensityParameters() {
        // Update DSP parameters based on intensity setting
        // Reset noise profile when intensity changes significantly
        if intensity < 0.1 {
            noiseFloor = 0.005
            previousGain = 1.0
            noiseProfile.removeAll()
        }
        
        // Adjust gate threshold based on intensity (gentler scaling)
        noiseGateThreshold = 0.01 + Float(intensity) * 0.02
    }
}

// MARK: - ML Model Placeholder

/*
 In production, you would include the actual Core ML model:
 
 import CoreML

 class SpeechEnhancement: MLModel {
     static func create(configuration: MLModelConfiguration) throws -> SpeechEnhancement {
         // Load the .mlmodel file
     }
     
     func prediction(input: SpeechEnhancementInput) throws -> SpeechEnhancementOutput {
         // Perform inference
     }
 }
 
 struct SpeechEnhancementInput: MLFeatureProvider {
     let audioInput: MLMultiArray
     
     var featureNames: Set<String> {
         return ["audioInput"]
     }
     
     func featureValue(for featureName: String) -> MLFeatureValue? {
         if featureName == "audioInput" {
             return MLFeatureValue(multiArray: audioInput)
         }
         return nil
     }
 }
 
 struct SpeechEnhancementOutput: MLFeatureProvider {
     let enhancedAudio: MLMultiArray
     
     var featureNames: Set<String> {
         return ["enhancedAudio"]
     }
     
     func featureValue(for featureName: String) -> MLFeatureValue? {
         if featureName == "enhancedAudio" {
             return MLFeatureValue(multiArray: enhancedAudio)
         }
         return nil
     }
 }
 */
