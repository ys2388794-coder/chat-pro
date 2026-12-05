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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// Chat Pro release lint compatibility v2: Android Lint in camera_x_android currently
// crashes in its JavaDoc parser on this runner; Flutter analyze remains enabled.
// Disable every lintVital task, including the aggregate lintVitalRelease task,
// so Gradle does not validate missing lint output files.
subprojects {
    tasks.configureEach {
        if (name.startsWith("lintVital")) {
            enabled = false
        }
    }
}

// Chat Pro plugin compileSdk pin: keep plugin AAR metadata at minCompileSdk 36
// so it matches the app module pinned to compileSdk = 36. Registered via
// gradle.beforeProject because subprojects may already be evaluated by the
// time a plain subprojects { afterEvaluate {} } block would run.
gradle.beforeProject {
    if (project != rootProject) {
        afterEvaluate {
            extensions.findByType(com.android.build.api.dsl.LibraryExtension::class.java)?.let {
                it.compileSdk = 36
            }
            extensions.findByType(com.android.build.api.dsl.ApplicationExtension::class.java)?.let {
                it.compileSdk = 36
            }
            // Some plugins (e.g. sentry_flutter) pin Kotlin languageVersion 1.6,
            // which modern Kotlin compilers reject; force 2.0 for plugin compiles.
            tasks.withType(org.jetbrains.kotlin.gradle.tasks.KotlinCompile::class.java).configureEach {
                compilerOptions.languageVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_0)
                compilerOptions.apiVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_0)
            }
        }
    }
}
