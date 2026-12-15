# R8 rules for release builds.
#
# flutter_local_notifications 17.x stores scheduled reminders with Gson.
# Without these rules R8 strips the generic type information Gson needs and
# scheduled notifications fail in release builds ("Missing type parameter").
# (Not needed from flutter_local_notifications 19 on.) Based on Gson's
# Android ProGuard example.

# Gson uses generic type information stored in a class file when working
# with fields, and annotations.
-keepattributes Signature
-keepattributes *Annotation*

-dontwarn sun.misc.**

# Classes that Gson serializes through reflection.
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer

# Keep fields annotated with @SerializedName even when they look unused.
-keepclassmembers,allowobfuscation class * {
  @com.google.gson.annotations.SerializedName <fields>;
}

# TypeToken and its subclasses keep their generic signature (R8 full mode).
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken
