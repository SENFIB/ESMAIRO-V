# Flutter and Kotlin rules are supplied by their plugins. Keep platform channel
# classes because the Android manifest and Flutter embedding instantiate them.
-keep class com.esmairo.vpnclient.** { *; }

# flutter_secure_storage's Tink dependency references compile-time-only
# Error Prone and JSR-305 annotations. They do not participate in runtime
# cryptography or serialization, so release shrinking may safely ignore their
# absent annotation classes rather than pulling analysis libraries into the APK.
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
