# Flutter & plugin keep rules for release R8 minification
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep offBeat native activities, widget provider, and JS/method-channel surfaces
-keep class com.offbeat.offbeat.MainActivity { *; }
-keep class com.offbeat.offbeat.SpotifyLoginActivity { *; }
-keep class com.offbeat.offbeat.OffbeatWidgetProvider { *; }

# audio_service / just_audio / media
-keep class com.ryanheise.audioservice.** { *; }
-keep class com.ryanheise.just_audio.** { *; }
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
-dontwarn org.checkerframework.**

# home_widget
-keep class es.antonborri.home_widget.** { *; }
