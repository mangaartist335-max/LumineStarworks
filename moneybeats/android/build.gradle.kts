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

// Offline / restricted build machines (MONEYBEATS_OFFLINE_BUILD=1) only.
// Some mirrors lack a few artifacts the plugins ask for, so close versions
// that are available are used instead. Normal builds are unaffected.
//  * shared_preferences_android (used by supabase_flutter) pins Kotlin
//    Gradle plugin 2.3.0 in its buildscript: use the app's 2.4.20.
//  * flutter_secure_storage asks for tink-android 1.23.0: use 1.22.0, with
//    gson 2.11.0; okio 3.9.1 (DataStore) becomes 3.9.0.
if (System.getenv("MONEYBEATS_OFFLINE_BUILD") == "1") {
    // Artifacts the mirror serves unreliably can be placed in ~/.m2 first
    // (only the modules listed here are taken from there).
    allprojects {
        val local = repositories.mavenLocal {
            content { includeModule("org.jetbrains.kotlinx", "kotlinx-serialization-json-jvm") }
        }
        repositories.remove(local)
        repositories.addFirst(local)
    }
    val appKotlinVersion = "2.4.20"
    subprojects {
        buildscript {
            configurations.configureEach {
                resolutionStrategy.eachDependency {
                    if (requested.group == "org.jetbrains.kotlin" &&
                        requested.version == "2.3.0" &&
                        requested.name != "kotlin-reflect"
                    ) {
                        useVersion(appKotlinVersion)
                        because("artifact available offline")
                    }
                }
            }
        }
        configurations.configureEach {
            resolutionStrategy.eachDependency {
                if (requested.group == "com.google.crypto.tink" && requested.name == "tink-android") {
                    useVersion("1.22.0")
                    because("artifact available offline")
                }
                if (requested.group == "com.google.code.gson" && requested.name == "gson") {
                    useVersion("2.11.0")
                    because("artifact available offline")
                }
                if (requested.group == "com.squareup.okio" && requested.name == "okio-jvm" && requested.version == "3.9.1") {
                    useVersion("3.9.0")
                    because("artifact available offline")
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
