// Altrobyte Lab on the Play Store (5 Dec 2026, founder): a Trusted Web Activity, the app that opens altrobytelab.com/learn
// full screen. The Flutter app's Android build does not compile (web-only libraries), and the learners' platform is the
// website anyway, so the store app shows the same pages and updates with every site deploy.
pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
plugins {
    id("com.android.application") version "9.3.1" apply false
}
dependencyResolutionManagement {
    repositories { google(); mavenCentral() }
}
rootProject.name = "altrobyte-lab-twa"
include(":app")
