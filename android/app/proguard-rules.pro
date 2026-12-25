# App-specific R8 rules. Libraries (Hilt, Compose, kotlinx.serialization, Navigation 3)
# ship their own consumer rules, so this file should stay close to empty.

# Keep line numbers for readable crash stack traces; the mapping file de-obfuscates them.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
