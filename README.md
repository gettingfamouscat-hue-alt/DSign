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

1. In **Settings → Certificates → +**, import your authorized personal or paid signing identity (`.p12`), its password, and the corresponding `.mobileprovision` file.
2. Open **Library → Import from Files** and choose an IPA. Imported originals and signed copies have separate sections. Open the imported app's actions to sign it.
3. Choose a certificate manually, or enable **Use newest matching Nex certificate** to query Nex before signing. DSign orders currently listed, in-date entries by issue date and checks their public provisioning profiles against your imported profiles. It uses the first exact match. A failed lookup or missing match stops the operation. The matching request sends no local profile, private key, or password to Nex.
4. In **Sources → +**, enter one AltStore-compatible JSON feed per line and save. GitHub file links and raw feed links are supported. **All Apps** combines the feeds. If any fail, successful imports are kept and the editor retains the failed links for retry.
5. In **Settings → Signing Options → Experiments**, enable **Enable Liquid Glass** to try it on future signatures. For one app, use **Properties → Experiments** on its signing screen. The result depends on the app's frameworks, custom controls, and iOS version. Keep the original IPA so you can sign another copy with the option off.

The Nex integration uses its [documented certificate catalog](https://sideloading.net/api/). A catalog status does not guarantee Apple will accept a particular installation.
