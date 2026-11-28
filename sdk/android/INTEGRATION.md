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

Use monotonically increasing versionCode and the existing permanent APK signing identity. Build privately, validate, then explicitly approve publication in Developer Hub. Central distribution is public; never upload credentials or APKs containing private embedded credentials. No automated public release on source pushes.

Required QA before production: absent/disabled manifest, offline startup, optional Later, required update retry, wrong package/version/hash/signature, installer denial/cancellation/success, activity recreation, screen reader focus, and active-work deferral. The current client requires device-level validation; mandatory UI is activity-local, not a system-level lock.
