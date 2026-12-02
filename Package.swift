// swift-tools-version:5.9
// Command-line test harness for the platform-independent core.
// The macOS application itself is built with SlapMyMac.xcodeproj.
import PackageDescription

let package = Package(
    name: "SlapMyMacCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "SlapMyMacCore",
            path: "Sources",
            exclude: [
                "App",
                "Views",
                "Audio/AVAudioInspector.swift",
                "Audio/AudioPlaybackEngine.swift",
                "Audio/WaveformLoader.swift",
                "Detection/MicrophoneDetectionSource.swift",
                "Detection/MotionSensorSource.swift",
                "Services/LoginItemManager.swift",
                "Services/SleepWakeManager.swift",
                "Services/SystemServices.swift",
                "Utilities/SystemInfo.swift",
            ],
            sources: [
                "Models",
                "Detection/ImpactDetector.swift",
                "Detection/Calibration.swift",
                "Detection/MotionTapDetector.swift",
                "Detection/RoutedDetectionSource.swift",
                "Audio/AudioImporter.swift",
                "Audio/AudioLibraryManager.swift",
                "Audio/TriggerCoordinator.swift",
                "Audio/Waveform.swift",
                "Services/DiagnosticsManager.swift",
                "Services/LegacyMigration.swift",
                "Services/MonitoringService.swift",
                "Services/SettingsManager.swift",
                "Utilities/TaskScheduler.swift",
            ]
        ),
        .testTarget(
            name: "SlapMyMacCoreTests",
            dependencies: ["SlapMyMacCore"],
            path: "Tests/SlapMyMacTests"
        ),
    ]
)
