#!/bin/bash

# VoiceClean Build Script
# This script generates the Xcode project and builds the application

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Configuration
PROJECT_NAME="VoiceClean"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
XCODEGEN_VERSION="15.0"
BUILD_TYPE="Release"

# Functions
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Check for XcodeGen
check_xcodegen() {
    log_info "Checking for XcodeGen..."
    
    if ! command -v xcodegen &> /dev/null; then
        log_warn "XcodeGen not found. Installing via Homebrew..."
        
        if ! command -v brew &> /dev/null; then
            log_error "Homebrew is not installed. Please install Homebrew first:"
            echo "  /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
            exit 1
        fi
        
        brew install xcodegen
        
        if ! command -v xcodegen &> /dev/null; then
            log_error "Failed to install XcodeGen"
            exit 1
        fi
    fi
    
    log_info "XcodeGen version: $(xcodegen --version)"
}

# Check for Xcode
check_xcode() {
    log_info "Checking for Xcode..."
    
    if ! command -v xcodebuild &> /dev/null; then
        log_error "Xcode command line tools not found. Please install Xcode."
        exit 1
    fi
    
    XCODE_VERSION=$(xcodebuild -version | head -n 1)
    log_info "Xcode version: $XCODE_VERSION"
}

# Generate Xcode project
generate_project() {
    log_info "Generating Xcode project..."
    
    cd "$PROJECT_DIR"
    
    # Check if project.yml exists
    if [ ! -f "project.yml" ]; then
        log_error "project.yml not found in $PROJECT_DIR"
        exit 1
    fi
    
    # Generate Xcode project
    xcodegen generate
    
    if [ ! -d "${PROJECT_NAME}.xcodeproj" ]; then
        log_error "Failed to generate Xcode project"
        exit 1
    fi
    
    log_info "Xcode project generated successfully"
}

# Build the project
build_project() {
    log_info "Building ${PROJECT_NAME}..."
    
    cd "$PROJECT_DIR"
    
    # Set environment variables for code signing
    export DEVELOPMENT_TEAM="${DEVELOPER_ID:-}"
    export CODE_SIGN_IDENTITY="Developer ID Application: ${DEVELOPER_NAME:-}"
    
    # Build the project
    xcodebuild \
        -project "${PROJECT_NAME}.xcodeproj" \
        -scheme "${PROJECT_NAME}" \
        -configuration "${BUILD_TYPE}" \
        -destination "platform=macOS" \
        CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY}" \
        CODE_SIGNING_REQUIRED=YES \
        CODE_SIGNING_ALLOWED=YES \
        build
    
    if [ $? -ne 0 ]; then
        log_error "Build failed"
        exit 1
    fi
    
    log_info "Build completed successfully"
}

# Run tests
run_tests() {
    log_info "Running tests..."
    
    cd "$PROJECT_DIR"
    
    xcodebuild \
        -project "${PROJECT_NAME}.xcodeproj" \
        -scheme "${PROJECT_NAME}" \
        -configuration "${BUILD_TYPE}" \
        -destination "platform=macOS" \
        test
    
    if [ $? -ne 0 ]; then
        log_warn "Some tests may have failed"
    else
        log_info "All tests passed"
    fi
}

# Sign and notarize the app
sign_and_notarize() {
    log_info "Signing and notarizing application..."
    
    cd "$PROJECT_DIR"
    
    APP_PATH="${BUILD_TYPE}/${PROJECT_NAME}.app"
    
    if [ ! -d "$APP_PATH" ]; then
        log_error "App not found at $APP_PATH"
        return 1
    fi
    
    # Sign the app
    codesign --force --sign "${CODE_SIGN_IDENTITY}" --entitlements "${PROJECT_NAME}/${PROJECT_NAME}.entitlements" --deep "$APP_PATH"
    
    if [ $? -ne 0 ]; then
        log_error "Code signing failed"
        return 1
    fi
    
    log_info "Application signed successfully"
    
    # Notarize (if Apple ID is provided)
    if [ -n "${APPLE_ID}" ] && [ -n "${APPLE_PASSWORD}" ]; then
        log_info "Submitting for notarization..."
        
        xcrun notarytool submit "$APP_PATH" \
            --apple-id "${APPLE_ID}" \
            --password "${APPLE_PASSWORD}" \
            --team-id "${TEAM_ID}" \
            --wait
        
        if [ $? -ne 0 ]; then
            log_warn "Notarization failed or was skipped"
        else
            log_info "Application notarized successfully"
            
            # Staple the ticket
            xcrun stapler staple "$APP_PATH"
        fi
    else
        log_warn "Apple ID not provided. Skipping notarization."
        log_warn "To enable notarization, set APPLE_ID, APPLE_PASSWORD, and TEAM_ID environment variables."
    fi
}

# Create DMG
create_dmg() {
    log_info "Creating DMG..."
    
    cd "$PROJECT_DIR"
    
    APP_PATH="${BUILD_TYPE}/${PROJECT_NAME}.app"
    DMG_NAME="${PROJECT_NAME}-${VERSION:-1.0.0}"
    
    if [ ! -d "$APP_PATH" ]; then
        log_error "App not found at $APP_PATH"
        return 1
    fi
    
    # Check for create-dmg
    if ! command -v create-dmg &> /dev/null; then
        log_warn "create-dmg not found. Installing via Homebrew..."
        brew install --cask create-dmg
    fi
    
    # Create DMG
    create-dmg \
        --volname "${PROJECT_NAME}" \
        --app-drop-link \
        --window-size 600 400 \
        "${DMG_NAME}.dmg" \
        "$APP_PATH"
    
    if [ $? -eq 0 ]; then
        log_info "DMG created: ${DMG_NAME}.dmg"
    else
        log_error "Failed to create DMG"
        return 1
    fi
}

# Clean build artifacts
clean() {
    log_info "Cleaning build artifacts..."
    
    cd "$PROJECT_DIR"
    
    rm -rf "${BUILD_TYPE}"
    rm -f "*.dmg"
    
    if [ -d "${PROJECT_NAME}.xcodeproj" ]; then
        rm -rf "${PROJECT_NAME}.xcodeproj"
    fi
    
    log_info "Clean completed"
}

# Print usage
usage() {
    echo "Usage: $0 [command]"
    echo ""
    echo "Commands:"
    echo "  all         Run full build pipeline (generate, build, test, sign, create DMG)"
    echo "  generate    Generate Xcode project only"
    echo "  build       Build the project"
    echo "  test        Run tests"
    echo "  sign        Sign and notarize the application"
    echo "  dmg         Create DMG package"
    echo "  release     Build, sign, and create DMG"
    echo "  clean       Clean build artifacts"
    echo "  help        Show this help message"
    echo ""
    echo "Environment Variables:"
    echo "  DEVELOPER_ID        Developer ID for code signing"
    echo "  DEVELOPER_NAME      Developer name for code signing"
    echo "  APPLE_ID            Apple ID for notarization"
    echo "  APPLE_PASSWORD      Apple ID password for notarization"
    echo "  TEAM_ID             Team ID for notarization"
    echo "  VERSION             Version number for DMG naming"
}

# Main
main() {
    echo "=========================================="
    echo "  VoiceClean Build Script"
    echo "=========================================="
    echo ""
    
    case "${1:-all}" in
        all)
            check_xcodegen
            check_xcode
            generate_project
            build_project
            run_tests
            sign_and_notarize
            create_dmg
            ;;
        generate)
            check_xcodegen
            check_xcode
            generate_project
            ;;
        build)
            check_xcode
            build_project
            ;;
        test)
            check_xcode
            run_tests
            ;;
        sign)
            sign_and_notarize
            ;;
        dmg)
            create_dmg
            ;;
        release)
            check_xcode
            build_project
            sign_and_notarize
            create_dmg
            ;;
        clean)
            clean
            ;;
        help|--help|-h)
            usage
            ;;
        *)
            log_error "Unknown command: $1"
            usage
            exit 1
            ;;
    esac
    
    log_info "Done!"
}

main "$@"
