# Pomegranate mobile — Android klasörünü oluşturur ve gerekli ayarları yapar.
# mobile klasöründe çalıştır:  powershell -ExecutionPolicy Bypass -File .\android_kurulum.ps1

$ErrorActionPreference = "Stop"

if (-not (Test-Path "android")) {
    flutter create . --platforms=android --org com.pomegranate --project-name pomegranate_mobile
}

# 1) AndroidManifest: kamera izni + yerel ağdaki http backend için cleartext
$manifest = "android/app/src/main/AndroidManifest.xml"
$m = Get-Content $manifest -Raw
if ($m -notmatch "android.permission.CAMERA") {
    $m = $m -replace "<application", "<uses-permission android:name=`"android.permission.CAMERA`" />`r`n    <uses-permission android:name=`"android.permission.INTERNET`" />`r`n    <application"
}
if ($m -notmatch "usesCleartextTraffic") {
    $m = $m -replace "<application", "<application android:usesCleartextTraffic=`"true`""
}
Set-Content $manifest $m -NoNewline
Write-Host "AndroidManifest guncellendi."

# 2) minSdk 26 (tflite_flutter ve ML Kit icin)
$gradleKts = "android/app/build.gradle.kts"
$gradle = "android/app/build.gradle"
if (Test-Path $gradleKts) {
    $g = Get-Content $gradleKts -Raw
    $g = $g -replace "minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 26"
    Set-Content $gradleKts $g -NoNewline
} elseif (Test-Path $gradle) {
    $g = Get-Content $gradle -Raw
    $g = $g -replace "minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 26"
    $g = $g -replace "minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 26"
    Set-Content $gradle $g -NoNewline
}
Write-Host "minSdk 26 yapildi."

# 3) tflite_flutter: Java 11 / Kotlin (JDK 21) hedef uyumsuzlugu derlemeyi durdurmasin
$props = "android/gradle.properties"
$p = Get-Content $props -Raw
if ($p -notmatch "kotlin.jvm.target.validation.mode") {
    Add-Content $props "`r`nkotlin.jvm.target.validation.mode=warning"
}
Write-Host "gradle.properties guncellendi."

if (-not (Test-Path "assets/models/mobilefacenet.tflite")) {
    Write-Warning "assets/models/mobilefacenet.tflite yok! README'deki 'Yuz modeli' adimina bak."
}

flutter pub get
Write-Host "Hazir. Telefonu bagla ve 'flutter run' calistir."
