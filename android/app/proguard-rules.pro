# Release-build shrinking rules (R8). Flutter adds this file automatically.

# WorkManager arrives with Google ML Kit (form coach body tracking) and starts
# when the app launches. It creates some classes by reflection, and the rules
# shipped with its old Room/WorkManager versions don't keep their constructors
# under R8 full mode. Without these the app crashes on launch with
# "Failed to create an instance of androidx.work.impl.WorkDatabase".
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.InputMerger { <init>(); }
-keep class * extends androidx.work.ListenableWorker {
    <init>(android.content.Context, androidx.work.WorkerParameters);
}

# ML Kit sets itself up through component registrars listed in the manifest
# and created by reflection. Their shipped rule keeps the classes but, under
# R8 full mode, not the constructors, so ML Kit's parts are never created and
# every camera frame fails with "Attempt to invoke virtual method
# 'java.lang.Class java.lang.Object.getClass()' on a null object reference".
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
