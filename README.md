# DSW-Voice - Voice Noise Reduction App

<p align="center">
  <img src="git-asset/logo-non-transparant.png" alt="DSW-Voice Logo" width="150">
</p>

**Dewi Saraswati Voice** - A macOS-native application that removes background noise from microphone input in real-time, providing clean, professional-quality voice audio. The application creates a virtual microphone device that other applications can use to receive processed audio.

![DSW-Voice Main Interface](git-asset/main-app.png)

## Features

- Real-time noise reduction using on-device machine learning (ML) and DSP algorithms
- Privacy-first architecture - all processing occurs locally
- Virtual microphone device for universal application compatibility
- Multiple noise suppression modes:
  - **Normal**: Lightweight DSP-based processing for low CPU usage
  - **RNNoise**: Deep learning-based noise suppression for better quality
  - **Voice Isolation**: macOS native voice isolation (macOS 13+)
- Minimal latency for seamless voice communication
- Beautiful SwiftUI interface with menu bar integration
- Selectable input and output devices
- One-time purchase with no subscription

![Noise Suppression Controls](git-asset/noice-supression.png)

## Requirements

- macOS 26.2 or later
- Apple Silicon (M1, M2, M3, M4) recommended
- 16GB RAM minimum (24GB recommended)
- Microphone input device

## Installation

### Option 1: Download DMG (Recommended)

1. Download the latest DSW-Voice.dmg from the releases page
2. Open the DMG file
3. Drag DSW-Voice.app to your Applications folder
4. Launch DSW-Voice from Applications or Spotlight

### Option 2: Build from Source

```bash
# Clone the repository
git clone https://github.com/madebyaris/dsw-voice.git
cd dsw-voice

# Run the build script
chmod +x build.sh
./build.sh all

# The DMG will be created in the Release directory
```

## Usage

### Getting Started

1. Launch DSW-Voice from your Applications folder
2. Grant microphone access when prompted
3. The application will appear in your menu bar
4. Select your input device from the menu bar dropdown

![Device Selection](git-asset/changing-input.png)

### Menu Bar Controls

- Click the DSW-Voice icon in the menu bar for quick controls
- Toggle audio processing on/off (mute output)
- Adjust noise reduction intensity
- Switch between noise suppression modes (Normal, RNNoise, Voice Isolation)
- Select input and output devices

### Virtual Microphone

After starting DSW-Voice, a virtual microphone device named "DSW-Voice Output" will appear in your system audio settings. Other applications can select this device as their audio input to receive noise-reduced audio.

### Settings

Access settings through the menu bar icon > Settings option.

Available settings:
- Noise suppression mode selection
- Noise reduction intensity slider
- Input device selection
- Output device selection

## Architecture

```
Physical Microphone → Audio Capture → Noise Reduction → Virtual Microphone → Applications
```

### Core Components

- **AudioCaptureEngine**: Captures audio from physical microphone using AVAudioEngine
- **VirtualMicrophoneDevice**: Creates virtual audio device using AVAudioEngine
- **NoiseReductionEngine**: Performs on-device ML inference and DSP for noise reduction
- **RNNoiseProcessor**: Swift implementation of RNNoise deep learning noise suppression
- **SwiftUI Interface**: Modern menu bar and main window interface

### Privacy

All audio processing occurs entirely on your device. No audio data is transmitted to external servers.

## Development

### Prerequisites

- Xcode 15.0 or later
- XcodeGen 15.0 or later
- Homebrew (for dependency management)

### Setup

```bash
# Install XcodeGen
brew install xcodegen

# Generate Xcode project
xcodegen generate

# Build the project
xcodebuild -project DSW-Voice.xcodeproj -scheme DSW-Voice -configuration Release build
```

### Project Structure

```
DSW-Voice/
├── App/                    # Application entry point
├── AudioEngine/            # Audio capture and virtual device
├── NoiseReduction/         # ML noise reduction engine
├── UI/                     # SwiftUI components
├── Settings/               # State management
├── Resources/              # Assets and Info.plist
├── Tests/                  # Unit and integration tests
├── project.yml             # XcodeGen configuration
└── build.sh               # Build automation script
```

### Testing

```bash
# Run all tests
./build.sh test

# Run specific test category
xcodebuild test -scheme DSW-Voice -only-testing:DSWVoiceTests/AudioProcessingTests
```

## Building for Distribution

```bash
# Full release build with signing and DMG creation
./build.sh release

# Or step by step:
./build.sh generate   # Generate project
./build.sh build      # Build
./build.sh sign       # Sign and notarize
./build.sh dmg        # Create DMG
```

### Code Signing

Set environment variables for code signing:

```bash
export DEVELOPER_ID="Developer ID Application: Your Name"
export DEVELOPER_NAME="Your Name"
export APPLE_ID="your@email.com"
export APPLE_PASSWORD="app-specific-password"
export TEAM_ID="YOUR_TEAM_ID"
./build.sh release
```

## Performance

The application is optimized for real-time audio processing:

- Target latency: < 20ms end-to-end
- CPU usage: < 15% on Apple Silicon (varies by mode)
- Memory footprint: < 200MB during processing
- Neural Engine acceleration on M-series chips (RNNoise mode)

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Run tests and ensure build passes
5. Submit a pull request

## License

This project is licensed under the MIT License - see the LICENSE file for details.

## Support

- GitHub: [github.com/madebyaris](https://github.com/madebyaris)
- Website: [madebyaris.com](https://madebyaris.com)
- Twitter: [@arisberikut](https://x.com/arisberikut)
- Email: support@dswvoice.app

## Author

Created by [Madebyaris](https://madebyaris.com)

**Supported by [MiniMax.io](https://minimax.io)**

<img src="git-asset/minimax-color-black.png" alt="MiniMax Logo" width="200">

## Acknowledgments

- Apple Core Audio and AVFoundation teams
- Core ML documentation and examples
- RNNoise project for deep learning noise suppression
- Open source audio processing community

---

**DSW-Voice** - Dewi Saraswati Voice - Clear audio, naturally.
