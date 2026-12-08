# DSign for iOS

DSign is a native iPhone and iPad IPA manager derived from [Feather](https://github.com/claration/Feather). Its signing engine runs on device. The project and upstream notices are distributed under the included [GPL license](LICENSE).

## Build

On a Mac with Xcode 26.3 or later, the iOS SDK, make, and jq, run the following from the project directory.

```sh
git submodule update --init --recursive
make iphoneos
```

The output is `packages/DSign.ipa`. The package uses an ad hoc signature for transport. To run it on a device, sign it with a development or distribution identity and a profile that permits installation on that device. For a development install, open `Feather.xcodeproj`, choose the Feather scheme, select your team and device, and run. The Home Screen display name is DSign.

Windows users with their own GitHub fork can push these changes and run **Actions → Release → Run workflow**. Download **DSign-iOS** from the successful run's artifacts.

## Use

1. Open **Library → Import IPA** and choose your files. Originals and signed copies are kept separately.
2. In **Identities**, choose **My AltStore identity** to sign with the account already configured in AltStore Classic. This path requires AltServer and starts the install in AltStore. **Local ad hoc** creates an exportable signature. Standard iOS installation requires re-signing that export with an Apple identity.
3. For personal or paid signing, connect a folder under **Identities**. Place one .p12 and its matching .mobileprovision in each subfolder. DSign lists the folders by name and checks the selected key, profile and profile expiry. Available identities persist for later selection. A separate file picker also accepts individual pairs.
4. In **Discover → Manage sources**, add featured repositories or paste one AltStore-compatible JSON URL per line. Discover combines the apps from those feeds.
5. In Library, tap **Sign**, choose an identity and optionally enable **Try Liquid Glass**. Export signed copies from the Signed menu or install a certificate-backed copy.

Under **Identities → Nex certificate catalog**, search by organization and switch between All, Active and Revoked. Active entries appear newest first. Tap a name to save your preference without importing a file. At signing time DSign checks its status again and matches its public profile to an authorized identity on this device. If the Nex API is unavailable, DSign reads the status table published by Nex on GitHub. Installing any particular app depends on device and profile eligibility.

DSign's app target uses its own SwiftUI interface, icon and launch mark. Feather supplies the IPA processing, signing, installation and storage backend. The existing store and bundle identifier are retained for upgrades.
