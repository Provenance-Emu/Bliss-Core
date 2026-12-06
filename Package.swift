// swift-tools-version:6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import Foundation
import PackageDescription

let HAVE_COCOATOUCH = "1"
let INLINE = "inline"
let NO_ZIP = "0"
let USE_STRUCTS = "1"
let __GCCUNIX__ = "1"
let __LIBRETRO__ = "0"

// MARK: - Engine

// The Bliss engine (libbliss, no Provenance modules) ships as a static
// XCFramework on this repository's GitHub releases, so app builds link it
// instead of compiling it. Release archives are built from this same target:
//   PV_BLISS_BUILD_ENGINE=1  manifest exposes only the engine (Scripts/build_engine.sh)
//   PV_BLISS_USE_BINARY=release (default once a release is pinned) | 1 (local
//   build/engine archive) | 0 (compile the engine from source)
// In binary mode libbliss keeps its headers and Clang module but compiles only
// a stub; its object code comes from BlissEngine.
let environment = ProcessInfo.processInfo.environment
let engineOnly = environment["PV_BLISS_BUILD_ENGINE"] == "1"
let engineRelease: (tag: String, checksum: String)? = ("engine-1.0.0", "ee4c4099b6ec2da48f8dc332d8a6203894a0e124b89462ba056b288a243b93ca")
let engineMode = environment["PV_BLISS_USE_BINARY"] ?? (engineRelease == nil ? "0" : "release")

let binaryEngine: Target?
switch (engineOnly ? "0" : engineMode, engineRelease) {
case ("release", let release?):
    binaryEngine = .binaryTarget(
        name: "BlissEngine",
        url: "https://github.com/Provenance-Emu/Bliss-Core/releases/download/\(release.tag)/BlissEngine.xcframework.zip",
        checksum: release.checksum)
case ("1", _):
    binaryEngine = .binaryTarget(name: "BlissEngine", path: "build/engine/BlissEngine.xcframework")
default:
    binaryEngine = nil
}
let engineBinaryDependency: [Target.Dependency] = binaryEngine.map { [.target(name: $0.name)] } ?? []

@MainActor func engineSources(_ sources: [String], stub: String) -> [String] {
    binaryEngine == nil ? sources : [stub]
}

let blissTarget = Target.target(
    name: "libbliss",
    dependencies: engineBinaryDependency,
    sources: engineSources(Sources.libbliss, stub: "engine_link.c"),
    packageAccess: true,
    cSettings: [
        .headerSearchPath("Bliss")
    ],
    cxxSettings: [

    ],
    linkerSettings: [
        .linkedLibrary("z")
    ]
)

// Only one Package may be created: SwiftPM serializes the instance it sees.
@MainActor func appPackage() -> Package { Package(
    name: "PVCoreBliss",
    platforms: [
        .iOS(.v17),
        .tvOS(.v17),
        .watchOS(.v9),
        .macOS(.v11),
        .macCatalyst(.v17),
        .visionOS(.v1)
    ],
    products: [
        .library(
            name: "PVBliss",
            targets: ["PVCoreBliss"]),
        .library(
            name: "PVBliss-Dynamic",
            type: .dynamic,
            targets: ["PVCoreBliss"]),
        .library(
            name: "PVBliss-Static",
            type: .static,
            targets: ["PVCoreBliss"]),
    ],
    dependencies: [
        .package(path: "../../PVCoreBridge"),
        .package(path: "../../PVCoreObjCBridge"),
        .package(path: "../../PVPlists"),
        .package(path: "../../PVEmulatorCore"),
        .package(path: "../../PVSupport"),
        .package(path: "../../PVAudio"),
        .package(url: "https://github.com/Provenance-Emu/PVLogging.git", .upToNextMinor(from: "1.0.1")),
        .package(path: "../../PVObjCUtils"),
        .package(name: "PVPrimitives", path: "../../PVPrimitives/"),
        .package(name: "PVNetplay", path: "../../PVNetplay"),

        .package(url: "https://github.com/Provenance-Emu/SwiftGenPlugin.git", from: "1.1.3"),
    ],
    targets: (binaryEngine.map { [$0] } ?? []) + [
        // MARK: --------- Core -----------
        .target(
            name: "PVCoreBliss",
            dependencies: [
                "PVEmulatorCore",
                "PVCoreBridge",
                "PVLogging",
                "PVAudio",
                "PVSupport",
                "PVPrimitives",
                "PVCoreBlissBridge",
                "libbliss",
            ],
            resources: [
                .process("Resources/Core.plist"),
                .copy("Resources/knowncarts.cfg"),
            ],
            cSettings: [
                   .headerSearchPath("../libbliss/Bliss/"),
            ],
            swiftSettings: [
                .interoperabilityMode(.Cxx)
            ],
            plugins: [
                .plugin(name: "SwiftGenPlugin", package: "SwiftGenPlugin")
            ]
        ),

        // MARK: --------- Bridge -----------
        .target(
            name: "PVCoreBlissBridge",
            dependencies: [
                "PVEmulatorCore",
                "PVCoreBridge",
                "PVCoreObjCBridge",
                "PVSupport",
                "PVPlists",
                "PVObjCUtils",
                "libbliss",
            ],
            resources: [
                .process("Resources/Core.plist"),
                .copy("Resources/knowncarts.cfg"),
            ],
            cSettings: [
                   .headerSearchPath("../libbliss/Bliss/"),
            ],
            cxxSettings: [
                .unsafeFlags([
                    "-fmodules",
                    "-fcxx-modules"
                ]),
            ],
            swiftSettings: [
                .interoperabilityMode(.Cxx)
            ]
        ),

        // MARK: --------- libbliss -----------

        blissTarget,

        // MARK: --------- Tests -----------
        
//        .testTarget(
//            name: "PVBlissTests",
//            dependencies: ["PVCoreBliss"])
    ],
    swiftLanguageModes: [.v5, .v6],
    cLanguageStandard: .gnu99,
    cxxLanguageStandard: .gnucxx14
) }

@MainActor func enginePackage() -> Package { Package(
    name: "BlissEngine",
    platforms: [.iOS(.v17), .tvOS(.v17)],
    products: [.library(name: "BlissEngine", type: .static, targets: [blissTarget.name])],
    targets: [blissTarget],
    cLanguageStandard: .gnu99,
    cxxLanguageStandard: .gnucxx14
) }

let package = engineOnly ? enginePackage() : appPackage()

enum Sources {
    static let libbliss: [String] = [
        "Bliss/core/Emulator.cpp",
        "Bliss/core/Peripheral.cpp",
        "Bliss/core/audio/AY38914.cpp",
        "Bliss/core/audio/AY38914_Channel.cpp",
        "Bliss/core/audio/AY38914_Registers.cpp",
        "Bliss/core/audio/AudioMixer.cpp",
        "Bliss/core/audio/AudioOutputLine.cpp",
        "Bliss/core/audio/Pokey.cpp",
        "Bliss/core/audio/Pokey_Registers.cpp",
        "Bliss/core/audio/SP0256.cpp",
        "Bliss/core/audio/SP0256_Registers.cpp",
        "Bliss/core/cpu/6502c.cpp",
        "Bliss/core/cpu/CP1610.cpp",
        "Bliss/core/cpu/Processor.cpp",
        "Bliss/core/cpu/ProcessorBus.cpp",
        "Bliss/core/input/InputConsumerBus.cpp",
        "Bliss/core/input/InputConsumerObject.cpp",
        "Bliss/core/input/InputProducerManager.cpp",
        "Bliss/core/input/JoystickInputProducer.cpp",
        "Bliss/core/input/KeyboardInputProducer.cpp",
        "Bliss/core/memory/MemoryBus.cpp",
        "Bliss/core/memory/RAM.cpp",
        "Bliss/core/memory/ROM.cpp",
        "Bliss/core/memory/ROMBanker.cpp",
        "Bliss/core/rip/CRC32.cpp",
        "Bliss/core/rip/Rip.cpp",
        "Bliss/core/rip/ioapi.c",
        "Bliss/core/rip/ripxbf.c",
        "Bliss/core/rip/unzip.c",
        "Bliss/core/video/AY38900.cpp",
        "Bliss/core/video/AY38900_Registers.cpp",
        "Bliss/core/video/Antic.cpp",
        "Bliss/core/video/Antic_Registers.cpp",
        "Bliss/core/video/BackTabRAM.cpp",
        "Bliss/core/video/GRAM.cpp",
        "Bliss/core/video/GROM.cpp",
        "Bliss/core/video/GTIA.cpp",
        "Bliss/core/video/GTIA_Registers.cpp",
        "Bliss/core/video/MOB.cpp",
        "Bliss/core/video/VideoBus.cpp",
        "Bliss/drivers/a5200/Atari5200.cpp",
        "Bliss/drivers/a5200/JoyPad.cpp",
        "Bliss/drivers/intv/ECS.cpp",
        "Bliss/drivers/intv/ECSKeyboard.cpp",
        "Bliss/drivers/intv/HandController.cpp",
        "Bliss/drivers/intv/Intellivision.cpp",
        "Bliss/drivers/intv/Intellivoice.cpp"
    ]
}
