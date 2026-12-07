# Privacy in Aulerya

This document describes the development preview. It is not a statement of App Store review or certification.

Aulerya requests Photos read/write access to the items you authorize. The app performs sorting, previewing, duplicate analysis and size measurement on the device. It does not require an account or a backend and does not upload photo originals to an Aulerya server.

Local application data includes photo identifiers, sorting choices, progress, deletion-operation records, preferences and a disposable size cache. A manually requested recovery may retain a local copy of unreadable progress. These files are not original photos. Operating-system backup or sync behavior is controlled by iOS.

PhotoKit may access iCloud Photos to retrieve media when needed. A confirmed system deletion may synchronize through iCloud to other devices. Recently Deleted and permanent deletion are managed by Apple Photos.

You can limit or revoke Photos access in iOS Settings. Reset sorting history in the app to clear normal local sorting progress; this does not delete or restore photos. Uninstalling removes the app's local container, not the Photos library. Do not uninstall just to renew a development signature.

The bundled privacy manifest describes applicable required-reason APIs. The app's behavior and declarations should be reviewed again before each distribution release.
