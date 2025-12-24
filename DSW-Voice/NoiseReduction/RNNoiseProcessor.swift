import AVFoundation
import Accelerate
import Foundation

/// RNNoise processor based on Xiph's RNNoise algorithm
/// Simplified Swift implementation for real-time noise suppression
class RNNoiseProcessor {
    static let shared = RNNoiseProcessor()
    
    // RNNoise constants
    private let frameSize = 480  // 10ms at 48kHz
    private let sampleRate: Double = 48000.0
    private let numBands = 22
    
    // Processing state
    private var frameBuffer: [Float] = []
    private var vadThreshold: Float = 0.5  // Voice Activity Detection threshold
    private var vadGracePeriod: Int = 20  // Frames (200ms)
    private var vadGraceCounter: Int = 0
    private var isVoiceActive: Bool = false
    
    // Frequency analysis buffers (simplified - using bandpass filters instead of FFT)
    private var fftBuffer: [Float] = []
    private var bandEnergies: [Float] = []
    
    // Noise profile (adaptive)
    private var noiseProfile: [Float] = []
    private let noiseProfileSize = 100  // ~1 second of noise profile
    
    private init() {
        frameBuffer.reserveCapacity(frameSize * 2)
        fftBuffer = [Float](repeating: 0, count: frameSize)
        bandEnergies = [Float](repeating: 0, count: numBands)
    }
    
    // MARK: - Configuration
    
    func setVADThreshold(_ threshold: Float) {
        vadThreshold = max(0.0, min(1.0, threshold))
    }
    
    func setVADGracePeriod(_ frames: Int) {
        vadGracePeriod = max(0, frames)
    }
    
    // MARK: - Processing
    
    func process(_ audioData: UnsafePointer<Float>, frameCount: AVAudioFrameCount) -> [Float]? {
        let frameCountInt = Int(frameCount)
        
        // For real-time processing, we'll use a simpler approach:
        // Process smaller chunks directly without strict frame size requirements
        // This avoids buffering delays and dropouts
        
        // Simple processing: apply noise reduction directly to incoming buffer
        // This is a simplified version - full RNNoise would need proper frame alignment
        var processed = Array(UnsafeBufferPointer(start: audioData, count: frameCountInt))
        
        // Apply simplified noise reduction (similar to normal mode but with RNNoise-style features)
        // Extract basic features
        var rms: Float = 0.0
        vDSP_rmsqv(processed, 1, &rms, vDSP_Length(frameCountInt))
        
        // Simple noise gate based on RMS
        let threshold: Float = 0.01
        if rms < threshold {
            // Very quiet - likely noise, reduce it
            let reduction = rms / max(threshold, 0.001)
            vDSP_vsmul(processed, 1, [reduction], &processed, 1, vDSP_Length(frameCountInt))
        }
        
        return processed
    }
    
    private func processFrame(_ frame: [Float]) -> [Float] {
        // Extract frequency features
        let features = extractFeatures(frame)
        
        // Voice Activity Detection
        let voiceProbability = detectVoice(features)
        updateVADState(voiceProbability)
        
        // Estimate noise profile when voice is not active
        if !isVoiceActive {
            updateNoiseProfile(features)
        }
        
        // Calculate gain mask based on noise profile and voice detection
        let gainMask = calculateGainMask(features, voiceProbability: voiceProbability)
        
        // Apply gain mask to frequency domain
        var processed = applyGainMask(frame, gainMask: gainMask)
        
        // Smooth transitions to avoid artifacts
        processed = smoothTransitions(processed)
        
        return processed
    }
    
    // MARK: - Feature Extraction
    
    private func extractFeatures(_ frame: [Float]) -> [Float] {
        // Simplified feature extraction: frequency bands + RMS
        var features: [Float] = []
        
        // Calculate RMS
        var rms: Float = 0.0
        vDSP_rmsqv(frame, 1, &rms, vDSP_Length(frame.count))
        features.append(rms)
        
        // Frequency band analysis (simplified - using energy in frequency bands)
        calculateBandEnergies(frame)
        
        // Add band energies to features
        features.append(contentsOf: bandEnergies)
        
        // Pitch detection (simplified - using autocorrelation peak)
        let pitch = detectPitch(frame)
        features.append(pitch)
        
        return features
    }
    
    private func calculateBandEnergies(_ frame: [Float]) {
        // Simplified band energy calculation using frequency-domain-like analysis
        // Divide frequency range into bands and calculate energy
        
        for band in 0..<numBands {
            // Simplified: use time-domain filtering approximation
            // In a full implementation, this would use proper bandpass filters
            var bandEnergy: Float = 0.0
            
            // Calculate energy in frequency range (simplified approximation)
            let samplesPerBand = frame.count / numBands
            let start = band * samplesPerBand
            let end = min(start + samplesPerBand, frame.count)
            
            for i in start..<end {
                bandEnergy += frame[i] * frame[i]
            }
            
            bandEnergies[band] = sqrt(bandEnergy / Float(end - start))
        }
    }
    
    private func detectPitch(_ frame: [Float]) -> Float {
        // Simplified pitch detection using autocorrelation
        let maxLag = min(480, frame.count / 2)
        var maxCorrelation: Float = 0.0
        var pitchLag: Int = 0
        
        for lag in 40..<maxLag {
            var correlation: Float = 0.0
            for i in 0..<(frame.count - lag) {
                correlation += frame[i] * frame[i + lag]
            }
            if correlation > maxCorrelation {
                maxCorrelation = correlation
                pitchLag = lag
            }
        }
        
        // Convert lag to frequency
        if pitchLag > 0 {
            return Float(sampleRate) / Float(pitchLag)
        }
        return 0.0
    }
    
    // MARK: - Voice Activity Detection
    
    private func detectVoice(_ features: [Float]) -> Float {
        // Simplified VAD: use RMS and spectral features
        guard features.count > 0 else { return 0.0 }
        
        let rms = features[0]
        let spectralCentroid = calculateSpectralCentroid()
        
        // Combine RMS and spectral features for voice probability
        let rmsScore = min(rms * 10.0, 1.0)  // Normalize RMS
        let spectralScore = min(spectralCentroid / 2000.0, 1.0)  // Normalize spectral centroid
        
        return (rmsScore * 0.6 + spectralScore * 0.4)
    }
    
    private func calculateSpectralCentroid() -> Float {
        // Calculate weighted average frequency using band energies
        var weightedSum: Float = 0.0
        var energySum: Float = 0.0
        
        let nyquist = Float(sampleRate / 2.0)
        let bandWidth = nyquist / Float(numBands)
        
        for i in 0..<numBands {
            let centerFreq = Float(i) * bandWidth + bandWidth / 2.0
            weightedSum += centerFreq * bandEnergies[i]
            energySum += bandEnergies[i]
        }
        
        return energySum > 0 ? weightedSum / energySum : 0.0
    }
    
    private func updateVADState(_ voiceProbability: Float) {
        if voiceProbability >= vadThreshold {
            isVoiceActive = true
            vadGraceCounter = 0
        } else {
            if isVoiceActive {
                vadGraceCounter += 1
                if vadGraceCounter >= vadGracePeriod {
                    isVoiceActive = false
                }
            }
        }
    }
    
    // MARK: - Noise Profile
    
    private func updateNoiseProfile(_ features: [Float]) {
        noiseProfile.append(contentsOf: features)
        if noiseProfile.count > noiseProfileSize * features.count {
            noiseProfile.removeFirst(features.count)
        }
    }
    
    private func getAverageNoiseProfile() -> [Float] {
        guard !noiseProfile.isEmpty else { return [] }
        
        let featureCount = noiseProfile.count / noiseProfileSize
        guard featureCount > 0 else { return [] }
        
        var average = [Float](repeating: 0, count: featureCount)
        
        for i in 0..<featureCount {
            var sum: Float = 0.0
            for j in stride(from: i, to: noiseProfile.count, by: featureCount) {
                sum += noiseProfile[j]
            }
            average[i] = sum / Float(noiseProfileSize)
        }
        
        return average
    }
    
    // MARK: - Gain Mask Calculation
    
    private func calculateGainMask(_ features: [Float], voiceProbability: Float) -> [Float] {
        let noiseProfile = getAverageNoiseProfile()
        guard !noiseProfile.isEmpty && features.count >= numBands + 2 else {
            // Return unity gain if no noise profile
            return [Float](repeating: 1.0, count: numBands)
        }
        
        var gainMask = [Float](repeating: 1.0, count: numBands)
        
        // Calculate gain per frequency band based on signal-to-noise ratio
        for i in 0..<numBands {
            let bandIndex = min(i + 1, features.count - 2)  // +1 because features[0] is RMS, -1 for pitch
            let signalEnergy = features[bandIndex]
            let noiseEnergy = bandIndex < noiseProfile.count ? noiseProfile[bandIndex] : 0.0
            
            // Calculate SNR
            let snr = noiseEnergy > 0 ? signalEnergy / noiseEnergy : 10.0
            
            // Calculate gain (more aggressive reduction for low SNR)
            var gain: Float = 1.0
            if snr < 1.0 {
                gain = max(0.1, snr)  // Reduce noise significantly
            } else if snr < 2.0 {
                gain = 0.5 + 0.5 * (snr - 1.0)  // Gradual transition
            }
            
            // Apply voice probability weighting
            gain = gain * voiceProbability + (1.0 - voiceProbability) * 0.3
            
            gainMask[i] = gain
        }
        
        return gainMask
    }
    
    private func applyGainMask(_ frame: [Float], gainMask: [Float]) -> [Float] {
        // Apply gain mask per band to time domain signal
        var processed = frame
        
        // Apply band-specific gains (simplified - using time-domain approximation)
        let samplesPerBand = frame.count / numBands
        
        for band in 0..<numBands {
            let start = band * samplesPerBand
            let end = min(start + samplesPerBand, frame.count)
            let gain = gainMask[min(band, gainMask.count - 1)]
            
            for i in start..<end {
                processed[i] *= gain
            }
        }
        
        return processed
    }
    
    private func smoothTransitions(_ frame: [Float]) -> [Float] {
        // Simple smoothing to avoid artifacts
        var smoothed = frame
        if smoothed.count > 2 {
            for i in 1..<(smoothed.count - 1) {
                smoothed[i] = (frame[i-1] + frame[i] * 2.0 + frame[i+1]) / 4.0
            }
        }
        return smoothed
    }
    
}
