# SPDX-FileCopyrightText: 2026 EgyHosting
# SPDX-License-Identifier: AGPL-3.0-or-later OR GPL-2.0-only
#
# R8 rules for release builds that have minification enabled (see app/build.gradle.kts).
# Libraries that ship their own consumer rules (androidx, Room, WorkManager, Gson, OkHttp, Glide, Coil,
# Media3, kotlinx.serialization, Dagger) are not repeated here.

# Readable stack traces in Play Console; mapping.txt is bundled in the AAB.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
-keepattributes Signature,InnerClasses,EnclosingMethod,Exceptions,*Annotation*

# App classes are persisted as JSON with Gson (database columns, preferences, E2EE metadata) and parsed from
# server responses, mostly without @SerializedName. Field names must survive, and constructors are kept so R8
# does not assume reflectively created model classes are never instantiated. Classes and methods are still
# renamed.
-keepclassmembers class com.owncloud.android.** { <fields>; <init>(...); }
-keepclassmembers class com.nextcloud.** { <fields>; <init>(...); }
-keepclassmembers class com.nmc.** { <fields>; <init>(...); }
-keepclassmembers class org.nextcloud.** { <fields>; <init>(...); }
-keepclassmembers class thirdparties.** { <fields>; <init>(...); }

# OfflineOperationTypeAdapter stores the simple class name of each operation in the database.
-keepnames class com.nextcloud.model.**

# BackgroundJobFactory resolves workers with Class.forName(), and WorkManager stores worker class names
# from earlier app versions in its database.
-keepnames class * extends androidx.work.ListenableWorker

# Nextcloud android-library: Gson models, OCS/WebDAV parsing and operations rely on reflection.
-keep class com.owncloud.android.lib.** { *; }
-keep class com.nextcloud.android.lib.** { *; }
-keep class com.nextcloud.common.** { *; }
-keep class com.nextcloud.extensions.** { *; }
-keep class com.nextcloud.operations.** { *; }

# Single sign-on for third-party apps: requests and responses are Java-serialized across apps, so class and
# field names must match the Nextcloud SSO library used by those apps.
-keep class com.nextcloud.android.sso.** { *; }
-keepclassmembers class * implements java.io.Serializable {
    static final long serialVersionUID;
    private static final java.io.ObjectStreamField[] serialPersistentFields;
    private void writeObject(java.io.ObjectOutputStream);
    private void readObject(java.io.ObjectInputStream);
    java.lang.Object writeReplace();
    java.lang.Object readResolve();
}

# Legacy HTTP/WebDAV stack used by the library and the app.
-keep class org.apache.commons.httpclient.** { *; }
-keep class org.apache.jackrabbit.** { *; }

# Security providers and crypto (algorithms are looked up by class name; Conscrypt uses JNI).
-keep class org.bouncycastle.** { *; }
-keep class org.conscrypt.** { *; }

# Calendar and contacts backup/import: ServiceLoader and reflective property factories.
-keep class net.fortuna.ical4j.** { *; }
-keep class ezvcard.** { *; }

# Document scanner (appscan module): VariantModule loads ScanPageContract by name; OpenCV calls back from JNI.
-keep class com.nextcloud.appscan.ScanPageContract { <init>(); }
-keep class com.zynksoftware.documentscanner.** { *; }
-keep class org.opencv.** { *; }

# Custom preferences and views inflated from XML.
-keep public class * extends android.preference.Preference { public <init>(...); }
-keep public class * extends androidx.preference.Preference { public <init>(...); }

# JavaScript bridges of the Text and Office editors.
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

# EventBus finds @Subscribe methods by reflection.
-keepclassmembers class * {
    @org.greenrobot.eventbus.Subscribe <methods>;
}
-keep enum org.greenrobot.eventbus.ThreadMode { *; }

# Optional dependencies referenced by libraries but not present on Android.
-dontwarn org.slf4j.impl.**
-dontwarn javax.naming.**
-dontwarn javax.cache.**
-dontwarn groovy.**
-dontwarn org.codehaus.groovy.**
-dontwarn org.jparsec.**
-dontwarn com.fasterxml.jackson.**
-dontwarn freemarker.**
-dontwarn org.osgi.**
-dontwarn com.android.org.conscrypt.**
-dontwarn org.apache.harmony.xnet.provider.jsse.**
-dontwarn sun.security.x509.**
-dontwarn aQute.bnd.annotation.**
-dontwarn javax.servlet.**
-dontwarn java.beans.**
-dontwarn java.time.zone.ZoneRulesProvider
-dontwarn com.github.benmanes.caffeine.cache.**
-dontwarn com.google.re2j.**
-dontwarn org.joda.convert.**
