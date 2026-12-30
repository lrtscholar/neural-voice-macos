// swift-tools-version: 6.2
// Local optimized fork of KokoroSwift (MIT License, based on mlalma/kokoro-ios
// & vicnaum/kokoro-ios). Optimized for Apple Silicon low-latency inference:
// zero per-phoneme/per-frame GPU syncs, gather-based alignment, pre-fused
// ConvWeighted layers, pre-transposed BiLSTM weights, cached STFT windows,
// and dual US/UK Misaki G2P caching.

import PackageDescription

let package = Package(
  name: "KokoroSwift",
  platforms: [
    .iOS(.v18), .macOS(.v15)
  ],
  products: [
    .library(
      name: "KokoroSwift",
      type: .dynamic,
      targets: ["KokoroSwift"]
    ),
  ],
  dependencies: [
    .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.29.1"),
    .package(url: "https://github.com/mlalma/MisakiSwift", exact: "1.0.5"),
    .package(url: "https://github.com/mlalma/MLXUtilsLibrary.git", exact: "0.0.6")
  ],
  targets: [
    .target(
      name: "KokoroSwift",
      dependencies: [
        .product(name: "MLX", package: "mlx-swift"),
        .product(name: "MLXFast", package: "mlx-swift"),
        .product(name: "MLXNN", package: "mlx-swift"),
        .product(name: "MLXRandom", package: "mlx-swift"),
        .product(name: "MLXFFT", package: "mlx-swift"),
        .product(name: "MisakiSwift", package: "MisakiSwift"),
        .product(name: "MLXUtilsLibrary", package: "MLXUtilsLibrary")
      ],
      resources: [
        .copy("../../Resources/")
      ]
    ),
  ]
)
