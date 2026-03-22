// swift-tools-version: 5.9
// ビルド検証用。Xcode.app未インストール環境でswift buildによるコンパイルチェックに使用。
// 本番ビルドはLotManager.xcodeproj（xcodegen生成）を使用すること。
import PackageDescription

let package = Package(
    name: "LotManager",
    platforms: [.iOS(.v17), .macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
    ],
    targets: [
        // 全ソースを1ターゲットにまとめてコンパイルチェック
        .target(
            name: "LotManagerAll",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
            path: ".",
            exclude: [
                "docs",
                "data",
                "project.yml",
                "Package.swift",
                "LotManager.xcodeproj",
                "LotManager/Resources",
                "LotManagerJA/Resources",
                // @main エントリポイントはライブラリビルドでは除外
                "LotManager/LotManagerApp.swift",
                "LotManagerJA/LotManagerJAApp.swift",
            ],
            sources: [
                "Shared",
                "LotManager/Services",
                "LotManager/ViewModels",
                "LotManager/Views",
                "LotManagerJA/Services",
                "LotManagerJA/ViewModels",
                "LotManagerJA/Views",
            ]
        ),
    ]
)
