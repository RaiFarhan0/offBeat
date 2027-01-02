# Flutter & plugin keep rules for release R8 minification
# (Flutter Gradle Plugin automatically includes its base embedding rules;
#  avoid keeping all of io.flutter.** so optional deferred-component classes can shrink.)
-keep class io.flutter.plugins.** { *; }

# Suppress optional Google Play Core references from Flutter deferred components
-dontwarn com.google.android.play.core.splitcompat.**
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**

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
