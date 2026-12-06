# Preserve JNI classes and callbacks invoked directly from Rust (sahayak-bridge).
-keep class io.github.bitdevcode.sahayak.RustBioJni {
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
