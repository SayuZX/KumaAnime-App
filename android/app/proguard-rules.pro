# JNI native entry points
-keepclasseswithmembernames class * { native <methods>; }

# Android manifest components and Flutter plugin registration are covered by AGP
# and the embedding's consumer rules. Keep only methods addressed from JNI.
-keepclasseswithmembers,includedescriptorclasses class app.kumaanime.** { native <methods>; }

# Room instantiates generated database implementations by name during WorkManager startup.
-keep class **_Impl extends androidx.room.RoomDatabase {
    public <init>();
}

-keep class io.flutter.plugins.GeneratedPluginRegistrant { public static void registerWith(...); }

-dontwarn app.kumaanime.**
# Play Core (Play Feature Delivery) isn't used — no dynamic feature modules —
# so let R8 strip it instead of keeping it whole.
-dontwarn com.google.android.play.core.**
-dontwarn org.checkerframework.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**

# Security: prevent easy string extraction
-obfuscationdictionary proguard_dict.txt
-classobfuscationdictionary proguard_dict.txt
-packageobfuscationdictionary proguard_dict.txt

# Aggressive shrinking/optimizing for release
-optimizationpasses 7
-allowaccessmodification
-mergeinterfacesaggressively
-overloadaggressively
-repackageclasses ''
-dontpreverify

# Remove logging in release (helps anti-crack)
-assumenosideeffects class android.util.Log {
    public static *** v(...);
    public static *** d(...);
    public static *** i(...);
}

-keep class org.webrtc.** { *; }
