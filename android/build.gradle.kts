allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// AGP 9 with android.builtInKotlin=false (gradle.properties): mobile_scanner, share_plus and
// shared_preferences_android still apply kotlin-android themselves and break under built-in Kotlin. But these
// plugins skip kotlin-android on AGP 9 and expect built-in Kotlin, so their Kotlin was never compiled
// ("cannot find symbol FilePickerPlugin"). Apply it for them. Remove this once those three are upgraded and
// builtInKotlin is true.
val needKotlinPlugin = setOf("file_picker", "universal_ble")
subprojects {
    if (name in needKotlinPlugin) {
        plugins.withId("com.android.library") { apply(plugin = "org.jetbrains.kotlin.android") }
    }
}

// share_plus 7.2.2 compiles against android-33, but its androidx libraries need 34+ (fails the release build's
// AAR metadata check). Compile it against the app's 37. Remove once share_plus is upgraded.
subprojects {
    if (name == "share_plus") {
        afterEvaluate {
            extensions.configure<com.android.build.api.dsl.LibraryExtension> { compileSdk = 37 }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
