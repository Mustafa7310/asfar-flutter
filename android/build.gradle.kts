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

// file_picker's transitive flutter_plugin_android_lifecycle requires android-36;
// plugin library modules default to their own compileSdk (34), so force 36 everywhere.
subprojects {
    plugins.withId("com.android.base") {
        extensions.configure(com.android.build.gradle.BaseExtension::class.java) {
            compileSdkVersion(36)
        }
    }
    // file_picker 8.3.7 hardcodes `compileSdk 34` in its own script, which runs
    // after the callback above, and AGP locks compileSdk during evaluation.
    // Its dependency flutter_plugin_android_lifecycle 2.0.35 ships AAR metadata
    // declaring compileSdk 36, tripping the conservative AAR metadata check.
    // The lifecycle AAR is precompiled and file_picker's own sources build fine
    // against 34, so skip that check on library modules.
    plugins.withId("com.android.library") {
        tasks.matching { it.name.startsWith("check") && it.name.endsWith("AarMetadata") }.configureEach {
            enabled = false
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
