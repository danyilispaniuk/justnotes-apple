// swift-tools-version: 5.9

// Swift Playgrounds app package for building JustNotes on an iPad.
// The Swift sources are copied in from ../JustNotes by scripts/make-playgrounds.sh;
// only this file is kept in git.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "JustNotes",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .iOSApplication(
            name: "JustNotes",
            targets: ["AppModule"],
            bundleIdentifier: "com.danyilispaniuk.justnotes",
            teamIdentifier: "",
            displayVersion: "1.0",
            bundleVersion: "1",
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "."
        )
    ]
)
