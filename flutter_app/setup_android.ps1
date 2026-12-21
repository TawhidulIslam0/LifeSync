# Run from flutter_app with Flutter 3.38.1 available on PATH.
$ErrorActionPreference = 'Stop'
if (-not (Test-Path 'android/app/src/main/AndroidManifest.xml')) {
  flutter create --platforms=android .
}
$manifest = 'android/app/src/main/AndroidManifest.xml'
$content = Get-Content $manifest -Raw
if ($content -notmatch 'android.permission.INTERNET') {
  $content = [regex]::Replace($content, '(<manifest[^>]*>)', ('$1' + "`r`n    <uses-permission android:name='android.permission.INTERNET' />"), 1)
}
if ($content -notmatch 'usesCleartextTraffic') {
  $content = $content -replace '<application', '<application android:usesCleartextTraffic="true"'
}
Set-Content -Path $manifest -Value $content -Encoding utf8
Write-Host 'Android platform generated and local-development network permission configured.'
Write-Host 'Cleartext HTTP is for local development only. Use HTTPS and disable it before release.'
