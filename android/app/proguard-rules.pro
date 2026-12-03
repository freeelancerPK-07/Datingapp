# Agora RTC Engine Proguard Rules
-keep class io.agora.** { *; }
-dontwarn io.agora.**

# Flutter CallKit Incoming & Firebase Messaging
-keep class com.hiennv.flutter_callkit_incoming.** { *; }
-dontwarn com.hiennv.flutter_callkit_incoming.**
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
