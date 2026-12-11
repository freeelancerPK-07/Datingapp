# Agora RTC Engine Proguard Rules
-keep class io.agora.** { *; }
-dontwarn io.agora.**

# Flutter CallKit Incoming & Firebase Messaging
-keep class com.hiennv.flutter_callkit_incoming.** { *; }
-dontwarn com.hiennv.flutter_callkit_incoming.**
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**

# Razorpay Proguard Rules
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keepattributes JavascriptInterface
-keepattributes *Annotation*
-dontwarn com.razorpay.**
-keep class com.razorpay.** {*;}
-optimizations !method/inlining/*
-keepclasseswithmembers class * {
    public void onPayment*(...);
}
