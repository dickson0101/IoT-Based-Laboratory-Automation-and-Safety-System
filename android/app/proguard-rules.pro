# Import from photo reads English text only (ML Kit's Latin reader). The
# plugin also mentions the Chinese, Devanagari, Japanese and Korean readers,
# which are not included, so the release build must not look for them.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
