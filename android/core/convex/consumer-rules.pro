# The Convex client calls its Rust core through JNA, which finds Java methods
# and fields by name at runtime. The AAR ships no keep rules, so R8 needs these.
-keep class com.sun.jna.** { *; }
-keepclassmembers class * extends com.sun.jna.** { public *; }
-keep class dev.convex.android.** { *; }
-dontwarn java.awt.**
