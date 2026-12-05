import java.util.Properties

plugins {
    id("com.android.application")
}

// The upload key lives outside the repo (~/.altrobyte-keys/altrobyte-lab-upload.properties); Play re-signs with its own
// app signing key. Never commit the key or its passwords.
val keyProps = Properties().apply {
    val f = file(System.getProperty("user.home") + "/.altrobyte-keys/altrobyte-lab-upload.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

android {
    namespace = "com.altrobyte.altrobytelab"
    compileSdk = 36

    defaultConfig {
        // The Play Console draft "Altrobyte Lab" (30 Oct 2026) has this package name.
        applicationId = "com.altrobyte.altrobytelab"
        minSdk = 23
        targetSdk = 36
        // Above the Flutter app's last code (1.3.0+4), in case a build of it ever reached the console.
        versionCode = 10
        versionName = "2.0.0"
    }

    signingConfigs {
        create("upload") {
            if (keyProps.isNotEmpty()) {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("upload")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation("com.google.androidbrowserhelper:androidbrowserhelper:2.5.0")
}
