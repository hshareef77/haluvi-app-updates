# Haluvi Android updater integration standard

Use these files in new Kotlin Android applications (minSdk 26 or later):
- Copy HaluviUpdater.kt and UpdateFileProvider.kt to app/src/main/java/mv/haluvi/updates/.
- Copy haluvi_update_paths.xml to app/src/main/res/xml/.
- Ensure androidx.core:core is a dependency.
- Add INTERNET and REQUEST_INSTALL_PACKAGES permissions.
- Register the provider inside application:
```xml
<provider android:name="mv.haluvi.updates.UpdateFileProvider"
 android:authorities="${applicationId}.haluviupdates"
 android:exported="false" android:grantUriPermissions="true">
 <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/haluvi_update_paths"/>
</provider>
```
Do not reuse the generic FileProvider class where another provider is registered.

Create one updater per main Activity:
```kotlin
private val updater by lazy { mv.haluvi.updates.HaluviUpdater(this) }
override fun onResume() {
    super.onResume()
    updater.resume()
}
override fun onActivityResult(requestCode:Int,resultCode:Int,data:android.content.Intent?) {
    super.onActivityResult(requestCode,resultCode,data)
    if(requestCode == mv.haluvi.updates.HaluviUpdater.INSTALL_REQUEST) {
        updater.onActivityResult(requestCode)
        return
    }
    // Existing result handlers.
}
```
Add a labeled Check for updates button calling updater.check(true). For apps with active transactions, calls, recording, navigation or server work, gate checks and installation on a verified idle state; recheck when safe. Never interrupt critical work. Test both installer permission denial and return from Settings. Do not require shared storage permission.

Use monotonically increasing versionCode and the existing permanent APK signing identity. Build privately, validate, then explicitly approve publication in Developer Hub. Central distribution is public; never upload credentials or APKs containing private embedded credentials. No automated approval or distribution occurs when a source build completes.

Manual checks announce whether no update is published, distribution is disabled, the installed version is current, or the installed version is newer than the publication. Download and installer errors identify checksum, package, version, signing-certificate and install-permission failures. The updater re-reads the public manifest immediately before opening Android's installer. Optional updates provide Update now and Later. A cancelled install does not immediately re-open the installer. Service failures do not block the host app based only on a stale required-update cache.

Applications with critical work must pass a truthful `safeToUpdate` callback (for example, false during bank monitoring, payments, active meetings, streaming or recording). The updater defers both checks and installation while this callback is false. An Activity callback cannot be a device-wide enforcement lock; required update UI should only be used where host operations can safely pause.

Required QA before production: absent/disabled manifest, offline startup, optional Later, required update, wrong package/version/hash/signature, installer denial/cancellation/success, interrupted download and restart, screen reader focus, and active-work deferral. The current client requires device-level validation.

Release source rule: integrate the updater on the application's main (release) branch, never only on a side branch. A release built from a branch without the updater can never be offered a later update, so people silently stay on that version. The shared `prepare-android-release-asset` action enforces this: it rejects an APK or AAB whose manifest lacks the `<applicationId>.haluviupdates` provider or `REQUEST_INSTALL_PACKAGES` (input `require-updater`, default `true`; set `false` only for an application deliberately not distributed through Developer Hub). Keep the copied SDK files unchanged; put application rules (for example, no checks in debug builds or while recording) in the `safeToUpdate` callback. `UpdateFileProvider.kt` must exist as its own file whenever the manifest registers `mv.haluvi.updates.UpdateFileProvider`.
