# Preserve JNI entrypoints, data classes, and callbacks invoked directly from Rust (sahayak-bridge).
-keep class io.github.bitdevcode.sahayak.RustBioJni {
    public static io.github.bitdevcode.sahayak.RustBioJni INSTANCE;
    public static *;
    native <methods>;
}

-keep class io.github.bitdevcode.sahayak.BiometricSlotHeaderJni {
    public <init>(java.lang.String, java.lang.String, byte[], byte[]);
    *;
}

-keep class io.github.bitdevcode.sahayak.BackoffMacManager {
    public long[] getClockSnapshot();
    public byte[] computeMac(byte[]);
    public boolean verifyMac(byte[], byte[]);
    public boolean hasVaultSentinel(java.lang.String);
    public void registerVaultSentinel(java.lang.String);
}

# Preserve flutter_rust_bridge and zxing-cpp native JNI symbols under R8 minification.
-keep class com.fzyzcjy.flutter_rust_bridge.** { *; }
-keep class io.flutter.plugins.** { *; }
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}
