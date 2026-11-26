# proguard-rules.pro - Lumflux Swift 1.1.0 (V0.6.0, MA-7): R8 rules for the release build.
# Flutter 3.47.7's Gradle plugin turns R8 on for release (minify + resource shrinking) and adds this
# file by itself, after proguard-android-optimize.txt and flutter_proguard_rules.pro
# (FlutterPlugin.kt). app/build.gradle.kts therefore names no proguard file.

# 1. The DooZ Android-nRF-Mesh-Library (vendored module :mesh, design 4.10). Its own consumer rules
#    (mesh-proguard-rules.pro) keep the same two packages; they are repeated here so the release
#    build does not depend on the library's buildType carrying consumerProguardFiles. Room entities
#    and DAOs, the Gson (de)serializers of the network export/import and the transport messages
#    the plugin calls (VendorModelMessage*, ConfigStatusMessage) all live in this package.
-keep class no.nordicsemi.android.mesh.** { *; }
-keep class org.spongycastle.** { *; }
# Keeping all of SpongyCastle keeps its LDAP certificate store (X509LDAPCertStoreSpi,
# LDAPStoreHelper), which references javax.naming, a package Android does not have. R8 stops with
# "Missing class javax.naming..." (the 8 classes of AGP's missing_rules.txt) unless told to ignore
# it. The mesh library uses SpongyCastle for ECDH, AES-CMAC and AES-CCM only, never LDAP.
-dontwarn javax.naming.**

# 2. The nordic_nrf_mesh plugin (fr.dooz.nordic_nrf_mesh): method-channel handlers, the event
#    streams, and one anonymous Gson TypeToken (DoozMeshNetwork "getProvisionersAsJson"). R8 full
#    mode drops the generic signature of a class that no rule keeps, and Gson 2.9.1 then throws
#    "Missing type parameter" at run time.
-keep class fr.dooz.nordic_nrf_mesh.** { *; }

# 3. Gson 2.9.1 (library and plugin) ships no R8 rules of its own.
-keepattributes Signature, InnerClasses, EnclosingMethod, *Annotation*
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer
-keepclassmembers,allowobfuscation class * {
    @com.google.gson.annotations.SerializedName <fields>;
}
-dontwarn sun.misc.**
