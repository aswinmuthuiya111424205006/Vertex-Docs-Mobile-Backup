# MLKit Text Recognition optional script models
-dontwarn com.google.mlkit.vision.text.**
-keep class com.google.mlkit.vision.** { *; }

# Flutter Local Notifications & Desugaring
-dontwarn java.time.**

# Razorpay SDK ProGuard Rules
-keepattributes *Annotation*
-dontwarn com.razorpay.**
-keep class com.razorpay.** { *; }
-optimizations !method/inlining/*

# Flutter Secure Storage
-keep class androidx.security.crypto.** { *; }

# Syncfusion PDF & Image decoders
-dontwarn com.syncfusion.**
-keep class com.syncfusion.** { *; }
