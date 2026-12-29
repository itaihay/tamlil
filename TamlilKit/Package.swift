// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "TamlilKit",
  platforms: [
    .iOS("27.0"),
    .macOS(.v14),
  ],
  products: [
    .library(name: "TamlilCore", targets: ["TamlilCore"]),
    .library(name: "TamlilEngine", targets: ["TamlilEngine"]),
  ],
  targets: [
    // Everything that can be reasoned about without a speech engine. It must
    // never depend on sherpa-onnx, so that it stays testable with `swift test`.
    .target(name: "TamlilCore"),
    .testTarget(name: "TamlilCoreTests", dependencies: ["TamlilCore"]),

    // The only code that imports sherpa-onnx and llama.cpp. It exists on iOS alone: on
    // other platforms the target is empty.
    .target(
      name: "TamlilEngine",
      dependencies: [
        "TamlilCore",
        "WhisperBridge",
        .target(name: "SherpaOnnxIOS", condition: .when(platforms: [.iOS])),
        .target(name: "OnnxRuntimeIOS", condition: .when(platforms: [.iOS])),
        .target(name: "LlamaIOS", condition: .when(platforms: [.iOS])),
      ],
      linkerSettings: [
        .linkedLibrary("c++", .when(platforms: [.iOS])),
        .linkedFramework("CoreML", .when(platforms: [.iOS])),
      ]
    ),

    // The only code that includes the headers of whisper.cpp, for the reason that its own
    // header gives.
    .target(
      name: "WhisperBridge",
      dependencies: [.target(name: "WhisperIOS", condition: .when(platforms: [.iOS]))]
    ),

    // sherpa-onnx 2.0.4 and the onnxruntime 1.28.2 it is built against, taken
    // as the release archives and checksums that the sherpa-onnx Swift package
    // itself declares. That package cannot be a dependency: resolving it also
    // downloads its macOS archives, which SwiftPM refuses to extract because
    // they contain dangling symlinks.
    .binaryTarget(
      name: "SherpaOnnxIOS",
      url:
        "https://github.com/k2-fsa/sherpa-onnx/releases/download/xcframework/sherpa-onnx-v2.0.4-ios-static.xcframework.zip",
      checksum: "4a4e58ea56acfb240003cb2fcf15c88117b3afbc75e779ab7fa12c7a005c8979"
    ),
    .binaryTarget(
      name: "OnnxRuntimeIOS",
      url:
        "https://github.com/csukuangfj/onnxruntime-libs/releases/download/v1.28.2/onnxruntime-ios-static-xcframework-1.28.2.xcframework.zip",
      checksum: "2c2299acbb461d26d4bac4bc85985d40e7c7177ed6072703ae0846d88b0b4599"
    ),

    // llama.cpp b10456, which runs the summary models. It is the last build found
    // whose archive has the simulator: later ones hold the phone and the Mac alone, and
    // with those nothing builds for the simulator.
    .binaryTarget(
      name: "LlamaIOS",
      url:
        "https://github.com/ggml-org/llama.cpp/releases/download/b10456/llama-b10456-xcframework.zip",
      checksum: "0223bedd0a01232399d943dcb72bc227882bc90df98e29d7a92343531a88cc02"
    ),

    // whisper.cpp 1.9.2, which runs the larger speech model.
    .binaryTarget(
      name: "WhisperIOS",
      url:
        "https://github.com/ggml-org/whisper.cpp/releases/download/v1.9.2/whisper-v1.9.2-xcframework.zip",
      checksum: "af74fed13ea7f2d5ca2a39d9f58ec177713fafd7cab63aef4e27b79f3ceca80b"
    ),
  ]
)
