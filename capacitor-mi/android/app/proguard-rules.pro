# Capacitor trae sus reglas (plugins, @PluginMethod). Lo propio:
-keep class ai.sociovirtual.mi.** { *; }
# GuardedPush pregunta por FirebaseApp por reflexion: el nombre no puede cambiar.
-keep class com.google.firebase.FirebaseApp { *; }
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,SourceFile,LineNumberTable
-dontwarn com.google.firebase.**
