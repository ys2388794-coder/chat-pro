from pathlib import Path
import re
import shutil

ANDROID = Path("android")


def find_block(text: str, name: str, start: int = 0):
    match = re.search(r"\b" + re.escape(name) + r"\s*\{", text[start:])
    if not match:
        return None
    opening = start + match.end() - 1
    depth = 0
    for index in range(opening, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return opening, index
    raise RuntimeError(f"Unclosed {name} block in generated Gradle file")


def configure_google_services():
    source = Path("google-services.json")
    if not source.is_file():
        print("google-services.json absent; skipping Google Services Gradle plugin")
        return

    shutil.copy2(source, ANDROID / "app" / "google-services.json")
    settings = next(
        (path for path in (ANDROID / "settings.gradle.kts", ANDROID / "settings.gradle") if path.exists()),
        None,
    )
    app = next(
        (path for path in (ANDROID / "app/build.gradle.kts", ANDROID / "app/build.gradle") if path.exists()),
        None,
    )
    if settings is None or app is None:
        raise RuntimeError("Flutter did not generate the expected Android Gradle files")

    settings_text = settings.read_text()
    if "com.google.gms.google-services" not in settings_text:
        block = find_block(settings_text, "plugins")
        if block is None:
            raise RuntimeError(f"Could not find a plugins block in {settings}")
        insertion = (
            '\n    id("com.google.gms.google-services") version "4.4.2" apply false\n'
            if settings.suffix == ".kts"
            else "\n    id 'com.google.gms.google-services' version '4.4.2' apply false\n"
        )
        settings_text = settings_text[: block[0] + 1] + insertion + settings_text[block[0] + 1 :]
        settings.write_text(settings_text)

    app_text = app.read_text()
    if "com.google.gms.google-services" not in app_text:
        block = find_block(app_text, "plugins")
        if block is None:
            raise RuntimeError(f"Could not find a plugins block in {app}")
        insertion = (
            '\n    id("com.google.gms.google-services")\n'
            if app.suffix == ".kts"
            else "\n    id 'com.google.gms.google-services'\n"
        )
        app_text = app_text[: block[0] + 1] + insertion + app_text[block[0] + 1 :]
        app.write_text(app_text)
    print("Enabled Google Services Gradle plugin for google-services.json")


def configure_gradle_memory():
    properties = ANDROID / "gradle.properties"
    lines = properties.read_text().splitlines() if properties.exists() else []
    managed_keys = (
        "org.gradle.jvmargs=",
        "org.gradle.daemon=",
        "org.gradle.workers.max=",
        "org.gradle.parallel=",
        "org.gradle.vfs.watch=",
        "kotlin.compiler.execution.strategy=",
    )
    lines = [line for line in lines if not line.startswith(managed_keys)]
    lines.extend(
        [
            "org.gradle.jvmargs=-Xmx3g -XX:MaxMetaspaceSize=1g -Dfile.encoding=UTF-8",
            "org.gradle.daemon=false",
            "org.gradle.workers.max=2",
            "org.gradle.parallel=false",
            "org.gradle.vfs.watch=false",
            "kotlin.compiler.execution.strategy=in-process",
        ]
    )
    properties.write_text("\n".join(lines) + "\n")


def enable_desugaring(text: str, kotlin: bool) -> str:
    if "isCoreLibraryDesugaringEnabled" not in text and "coreLibraryDesugaringEnabled" not in text:
        marker = re.search(r"(?m)^\s*compileOptions\s*\{", text)
        if not marker:
            raise RuntimeError("Could not find compileOptions in the Android app Gradle file")
        option = (
            "\n        isCoreLibraryDesugaringEnabled = true"
            if kotlin
            else "\n        coreLibraryDesugaringEnabled true"
        )
        text = text[: marker.end()] + option + text[marker.end() :]
    if "desugar_jdk_libs" not in text:
        dependency = (
            '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
            if kotlin
            else "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
        )
        text += dependency
    return text


def disable_broken_release_lint():
    root_build = next(
        (path for path in (ANDROID / "build.gradle.kts", ANDROID / "build.gradle") if path.exists()),
        None,
    )
    if root_build is None:
        raise RuntimeError("Could not find generated Android root Gradle file")
    text = root_build.read_text()
    marker = "Chat Pro release lint compatibility v2"
    if marker in text:
        return
    if root_build.suffix == ".kts":
        workaround = '''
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
'''
    else:
        workaround = '''
// Chat Pro release lint compatibility v2: Android Lint in camera_x_android currently
// crashes in its JavaDoc parser on this runner; Flutter analyze remains enabled.
// Disable every lintVital task, including the aggregate lintVitalRelease task,
// so Gradle does not validate missing lint output files.
subprojects {
    tasks.configureEach {
        if (name.startsWith('lintVital')) {
            enabled = false
        }
    }
}
'''
    root_build.write_text(text + workaround)


def configure_sdk_versions(text: str, kotlin: bool) -> str:
    """Pin SDK versions explicitly so release APKs target current Android.

    compileSdk = 35, targetSdk = 35, minSdk = 23 regardless of the Flutter
    SDK defaults baked into the generated Gradle files.
    """
    if kotlin:
        assignments = {
            "compileSdk": "compileSdk = 35",
            "targetSdk": "targetSdk = 35",
            "minSdk": "minSdk = 23",
        }
    else:
        assignments = {
            "compileSdk": "compileSdk 35",
            "targetSdk": "targetSdk 35",
            "minSdk": "minSdk 23",
        }

    for name, replacement in assignments.items():
        pattern = re.compile(
            r"(?m)^(\s*)" + name + r"(?:Version)?\b\s*(?:=)?\s*[^\n]*$"
        )
        text, count = pattern.subn(lambda m: m.group(1) + replacement, text, count=1)
        if count:
            continue
        # Not present: insert it in the most specific enclosing block.
        if name == "compileSdk":
            block = find_block(text, "android")
            if block is None:
                raise RuntimeError("Could not find android block to set compileSdk")
            indent = "    "
            text = text[: block[0] + 1] + f"\n{indent}{replacement}" + text[block[0] + 1 :]
        else:
            block = find_block(text, "defaultConfig")
            if block is None:
                android_block = find_block(text, "android")
                if android_block is None:
                    raise RuntimeError("Could not find android block to set SDK versions")
                insertion = f"\n    defaultConfig {{\n        {replacement}\n    }}\n"
                text = text[: android_block[1]] + insertion + text[android_block[1] :]
            else:
                text = text[: block[0] + 1] + f"\n        {replacement}" + text[block[0] + 1 :]
    return text


def force_plugin_compile_sdk():
    """Compile plugin subprojects against SDK 35 as well.

    Several Flutter plugin projects default to compileSdk 36, so their AAR
    metadata declares minCompileSdk 36 and :app:checkReleaseAarMetadata
    rejects an app pinned to compileSdk = 35. Disabling that check is not an
    option (bundleReleaseAar consumes its output), so instead every Android
    library/application subproject is forced to compileSdk 35 after its own
    evaluation, which regenerates matching AAR metadata.
    """
    root_build = next(
        (path for path in (ANDROID / "build.gradle.kts", ANDROID / "build.gradle") if path.exists()),
        None,
    )
    if root_build is None:
        raise RuntimeError("Could not find generated Android root Gradle file")
    text = root_build.read_text()
    marker = "Chat Pro plugin compileSdk pin"
    if marker in text:
        return
    if root_build.suffix == ".kts":
        workaround = '''
// Chat Pro plugin compileSdk pin: keep plugin AAR metadata at minCompileSdk 35
// so it matches the app module pinned to compileSdk = 35. Registered via
// gradle.beforeProject because subprojects may already be evaluated by the
// time a plain subprojects { afterEvaluate {} } block would run.
gradle.beforeProject {
    if (project != rootProject) {
        afterEvaluate {
            extensions.findByType(com.android.build.api.dsl.LibraryExtension::class.java)?.let {
                it.compileSdk = 35
            }
            extensions.findByType(com.android.build.api.dsl.ApplicationExtension::class.java)?.let {
                it.compileSdk = 35
            }
        }
    }
}

// AndroidX Core 1.17+ AARs declare minCompileSdk 36, which checkReleaseAarMetadata
// rejects for a compileSdk 35 build; 1.16.0 is the last Core line built on API 35.
subprojects {
    configurations.all {
        resolutionStrategy {
            force("androidx.core:core:1.16.0", "androidx.core:core-ktx:1.16.0")
        }
    }
}
'''
    else:
        workaround = '''
// Chat Pro plugin compileSdk pin: keep plugin AAR metadata at minCompileSdk 35
// so it matches the app module pinned to compileSdk = 35. Registered via
// gradle.beforeProject because subprojects may already be evaluated by the
// time a plain subprojects { afterEvaluate {} } block would run.
gradle.beforeProject { project ->
    if (project != rootProject) {
        project.afterEvaluate {
            def libraryExtension = project.extensions.findByType(com.android.build.api.dsl.LibraryExtension)
            if (libraryExtension != null) {
                libraryExtension.compileSdk = 35
            }
            def applicationExtension = project.extensions.findByType(com.android.build.api.dsl.ApplicationExtension)
            if (applicationExtension != null) {
                applicationExtension.compileSdk = 35
            }
        }
    }
}

// AndroidX Core 1.17+ AARs declare minCompileSdk 36, which checkReleaseAarMetadata
// rejects for a compileSdk 35 build; 1.16.0 is the last Core line built on API 35.
subprojects {
    configurations.all {
        resolutionStrategy {
            force 'androidx.core:core:1.16.0', 'androidx.core:core-ktx:1.16.0'
        }
    }
}
'''
    root_build.write_text(text + workaround)


def configure_release_build():
    app = next(
        (path for path in (ANDROID / "app/build.gradle.kts", ANDROID / "app/build.gradle") if path.exists()),
        None,
    )
    if app is None:
        raise RuntimeError("Could not find generated Android app Gradle file")
    kotlin = app.suffix == ".kts"
    text = enable_desugaring(app.read_text(), kotlin)
    text = configure_sdk_versions(text, kotlin)

    build_types = find_block(text, "buildTypes")
    if build_types is None:
        android_block = find_block(text, "android")
        if android_block is None:
            raise RuntimeError(f"Could not find android block in {app}")
        insertion = "\n    buildTypes {\n        release {\n        }\n    }\n"
        text = text[: android_block[1]] + insertion + text[android_block[1] :]
        build_types = find_block(text, "buildTypes")

    release = find_block(text, "release", build_types[0] + 1)
    if release is None or release[1] > build_types[1]:
        insertion = "\n        release {\n        }\n"
        text = text[: build_types[1]] + insertion + text[build_types[1] :]
        build_types = find_block(text, "buildTypes")
        release = find_block(text, "release", build_types[0] + 1)
    if release is None:
        raise RuntimeError(f"Could not create release buildType in {app}")

    body = text[release[0] + 1 : release[1]]
    body = re.sub(
        r"(?m)^\s*(?:isMinifyEnabled|minifyEnabled|isShrinkResources|shrinkResources|signingConfig|proguardFiles)\b[^\n]*(?:\n|$)",
        "",
        body,
    )
    # Minification/shrinking stay OFF: R8/ProGuard stripping broke native and
    # reflection-based classes (Firebase, Drift/SQLite, WebRTC) and crashed the
    # release APK on launch. --split-per-abi alone keeps the arm64 APK ~45-50 MB.
    if kotlin:
        config = (
            "\n            signingConfig = signingConfigs.getByName(\"debug\")\n"
            "            isMinifyEnabled = false\n"
            "            isShrinkResources = false\n"
            "            proguardFiles(getDefaultProguardFile(\"proguard-android-optimize.txt\"), \"proguard-rules.pro\")\n"
        )
    else:
        config = (
            "\n            signingConfig signingConfigs.debug\n"
            "            minifyEnabled false\n"
            "            shrinkResources false\n"
            "            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'\n"
        )
    text = text[: release[0] + 1] + config + body + text[release[1] :]
    app.write_text(text)

    shutil.copy2(Path("tool/proguard-rules.pro"), ANDROID / "app/proguard-rules.pro")
    print(
        f"Configured release signing, SDK 35/35/23, minify/shrink disabled, "
        f"ProGuard rules and desugaring in {app}"
    )


def main():
    configure_google_services()
    configure_gradle_memory()
    configure_release_build()
    disable_broken_release_lint()
    force_plugin_compile_sdk()


if __name__ == "__main__":
    main()
