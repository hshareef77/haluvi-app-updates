# haluvi-app-updates
# Haluvi App Updates

This public repository contains only explicitly approved Android APKs, update manifests and the client SDK. Original application source repositories and signing credentials remain outside this repository.

`distribution/version-floors/<package>.json` stores a durable minimum internal version code and, once the first APK is approved, its signing certificate identity. These records are retained when an update is disabled or an older release is removed. Approved APK release titles use `Application Name vVersion`; APK assets use `Application-Name-vVersion.apk`.

The Android SDK updater reads the manifest on each manual check, distinguishes unpublished, disabled, current and newer states, verifies size, SHA-256, package, version code and signer, then checks approval again immediately before installation. It observes the host application's `safeToUpdate` callback so callers can defer checks during critical operations.

See [`sdk/android/INTEGRATION.md`](sdk/android/INTEGRATION.md) for client integration and lifecycle requirements.
