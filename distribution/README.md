# Approved Android updates
Only explicitly approved APKs belong in GitHub Releases here. Public downloads are accessible to everyone. Source repositories, credentials and signing keys must remain separate.

Manifest URL: https://raw.githubusercontent.com/hshareef77/haluvi-app-updates/main/distribution/apps/<applicationId>.json

Each manifest contains schemaVersion (1), packageName, versionCode (positive integer), versionName, description, required (boolean), enabled (boolean), downloadUrl (HTTPS GitHub release asset in this repository), sha256 (lowercase hex), and sizeBytes. A missing manifest or temporary network error is not an update. Never automatically publish development builds. Publish APK first, then manifest. Pause by setting enabled false. Never publish a lower version code. Do not overwrite an existing APK asset.

Clients must compare the installed versionCode and verify SHA-256, package name, version code and signing certificate before installation. Store files in private cache. Mandatory updates block normal use after a valid requirement is received; allow retry and recheck. Android may require installation confirmation.
