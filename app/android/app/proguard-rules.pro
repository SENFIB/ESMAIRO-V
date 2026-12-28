# Flutter and Kotlin rules are supplied by their plugins. Keep platform channel
# classes because the Android manifest and Flutter embedding instantiate them.
-keep class com.esmairo.vpnclient.** { *; }
# Upstream OpenVPN external API parcelable/AIDL client types are reflected by
# Binder and must keep their wire names.
-keep class de.blinkt.openvpn.api.** { *; }
