// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "notulis",
  platforms: [.macOS(.v15)],
  dependencies: [
    // Versi dikunci: perubahan perilaku transkripsi harus diuji dulu.
    .package(url: "https://github.com/argmaxinc/argmax-oss-swift.git", exact: "1.2.0"),
    .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0"),
  ],
  targets: [
    .target(name: "NotulisInti"),
    .executableTarget(
      name: "notulis",
      dependencies: [
        "NotulisInti",
        .product(name: "WhisperKit", package: "argmax-oss-swift"),
        .product(name: "SpeakerKit", package: "argmax-oss-swift"),
        .product(name: "ArgumentParser", package: "swift-argument-parser"),
      ]),
    .testTarget(name: "NotulisIntiTests", dependencies: ["NotulisInti"]),
  ]
)
