// swift-tools-version: 6.0
import PackageDescription

let speechHeaders: [SwiftSetting] = [.unsafeFlags(["-I/opt/homebrew/include"])]

let package = Package(
    name: "InkVoice",
    platforms: [.macOS("27.3")],
    products: [
        .library(name: "InkVoiceCore", targets: ["InkVoiceCore"]),
        .executable(name: "inkvoice-bench", targets: ["InkVoiceBench"]),
        .executable(name: "inkvoice-eval", targets: ["InkVoiceEval"]),
        .executable(name: "inkvoice-vocab", targets: ["InkVoiceVocabLab"]),
        .executable(name: "InkVoice", targets: ["InkVoiceApp"])
    ],
    targets: [
        .target(name: "InkVoiceCore"),
        .systemLibrary(name: "CLocalSpeech", providers: [.brew(["whisper.cpp"])]),
        .target(name: "LocalSpeech", dependencies: ["CLocalSpeech", "InkVoiceCore"],
                swiftSettings: speechHeaders,
                linkerSettings: [.unsafeFlags(["-L/opt/homebrew/lib"])]),
        .executableTarget(name: "InkVoiceEval", dependencies: ["InkVoiceCore", "LocalSpeech"],
                          path: "Tools/Eval", swiftSettings: speechHeaders),
        .executableTarget(name: "InkVoiceVocabLab", dependencies: ["InkVoiceCore", "LocalSpeech"],
                          path: "Tools/Vocab", swiftSettings: speechHeaders),
        .executableTarget(name: "InkVoiceApp", dependencies: ["InkVoiceCore", "LocalSpeech"],
                          swiftSettings: speechHeaders),
        .executableTarget(name: "InkVoiceBench", dependencies: ["InkVoiceCore"], path: "Tools/Bench"),
        .testTarget(name: "InkVoiceAudioTests", dependencies: ["InkVoiceApp"], swiftSettings: speechHeaders),
        .testTarget(name: "InkVoiceCoreTests", dependencies: ["InkVoiceCore"])
    ]
)
