from pathlib import Path
import os
import re
import shutil

ANDROID = Path("android")
IOS = Path("ios")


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


def remove_google_services():
    """Firebase has been removed: strip the Google Services Gradle plugin
    and any legacy google-services.json from the generated Android project."""
    for path in (ANDROID / "app" / "google-services.json", Path("google-services.json")):
        if path.is_file():
            path.unlink()
    for gradle in (
        ANDROID / "settings.gradle.kts",
        ANDROID / "settings.gradle",
        ANDROID / "app/build.gradle.kts",
        ANDROID / "app/build.gradle",
    ):
        if not gradle.is_file():
            continue
        lines = gradle.read_text().splitlines()
        kept = [line for line in lines if "com.google.gms.google-services" not in line]
        if len(kept) != len(lines):
            gradle.write_text("\n".join(kept) + "\n")
    print("Removed Google Services Gradle plugin / google-services.json (Firebase removed)")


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

    targetSdk = 35 and minSdk = 23, exactly as required; targetSdk is what
    controls the "made for an older Android version" install warning.
    compileSdk is pinned to 36 (matching current Flutter): plugin AARs and
    AndroidX Core 1.17+ declare minCompileSdk 36 and plugin sources use API
    36 symbols, so a compileSdk of 35 fails checkReleaseAarMetadata and
    javac with "cannot find symbol" (verified repeatedly in CI). compileSdk
    only selects the API surface compiled against; it does not change the
    targeted runtime behavior.
    """
    if kotlin:
        assignments = {
            "compileSdk": "compileSdk = 36",
            "targetSdk": "targetSdk = 35",
            "minSdk": "minSdk = 23",
        }
    else:
        assignments = {
            "compileSdk": "compileSdk 36",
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
    """Compile plugin subprojects against SDK 36 as well.

    Keeps every Android library/application subproject on the same
    compileSdk as the app module so their AAR metadata (minCompileSdk)
    matches and :app:checkReleaseAarMetadata passes.
    """
    root_build = next(
        (path for path in (ANDROID / "build.gradle.kts", ANDROID / "build.gradle") if path.exists()),
        None,
    )
    if root_build is None:
        raise RuntimeError("Could not find generated Android root Gradle file")
    text = root_build.read_text()
    marker = "Chat Pro plugin compileSdk pin"  # also forces Kotlin language 2.0
    if marker in text:
        return
    if root_build.suffix == ".kts":
        workaround = '''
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
'''
    else:
        workaround = '''
// Chat Pro plugin compileSdk pin: keep plugin AAR metadata at minCompileSdk 36
// so it matches the app module pinned to compileSdk = 36. Registered via
// gradle.beforeProject because subprojects may already be evaluated by the
// time a plain subprojects { afterEvaluate {} } block would run.
gradle.beforeProject { project ->
    if (project != rootProject) {
        project.afterEvaluate {
            def libraryExtension = project.extensions.findByType(com.android.build.api.dsl.LibraryExtension)
            if (libraryExtension != null) {
                libraryExtension.compileSdk = 36
            }
            def applicationExtension = project.extensions.findByType(com.android.build.api.dsl.ApplicationExtension)
            if (applicationExtension != null) {
                applicationExtension.compileSdk = 36
            }
            // Some plugins (e.g. sentry_flutter) pin Kotlin languageVersion 1.6,
            // which modern Kotlin compilers reject; force 2.0 for plugin compiles.
            project.tasks.withType(org.jetbrains.kotlin.gradle.tasks.KotlinCompile).configureEach {
                compilerOptions.languageVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_0)
                compilerOptions.apiVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_0)
            }
        }
    }
}
'''
    root_build.write_text(text + workaround)

SIGNING_ENV_VARS = (
    "KEYSTORE_FILE",
    "KEYSTORE_PASSWORD",
    "KEY_ALIAS",
    "KEY_PASSWORD",
)


def ensure_release_signing(text: str, kotlin: bool) -> str:
    """Point the release build at the app's real keystore.

    A release APK signed with the debug signing config gets a different
    certificate on every machine, so it can never be installed over an
    existing install: the user has to uninstall first, which wipes app data.
    Fail loudly rather than fall back to debug.
    """
    missing = [name for name in SIGNING_ENV_VARS if not os.environ.get(name)]
    if missing:
        raise SystemExit(
            "Release signing secrets are missing: "
            + ", ".join(missing)
            + ". The release APK must be signed with the app's real keystore "
            "(chat-pro-release.p12). Set these repository secrets and re-run the "
            "build. Refusing to sign a release APK with the debug key."
        )
    if "chatProRelease" in text:
        return text
    if kotlin:
        block = (
            "\n    signingConfigs {\n"
            "        create(\"chatProRelease\") {\n"
            "            storeFile = file(System.getenv(\"KEYSTORE_FILE\"))\n"
            "            storePassword = System.getenv(\"KEYSTORE_PASSWORD\")\n"
            "            keyAlias = System.getenv(\"KEY_ALIAS\")\n"
            "            keyPassword = System.getenv(\"KEY_PASSWORD\")\n"
            "        }\n"
            "    }\n"
        )
    else:
        block = (
            "\n    signingConfigs {\n"
            "        chatProRelease {\n"
            "            storeFile file(System.getenv(\"KEYSTORE_FILE\"))\n"
            "            storePassword System.getenv(\"KEYSTORE_PASSWORD\")\n"
            "            keyAlias System.getenv(\"KEY_ALIAS\")\n"
            "            keyPassword System.getenv(\"KEY_PASSWORD\")\n"
            "        }\n"
            "    }\n"
        )
    android_block = find_block(text, "android")
    if android_block is None:
        raise RuntimeError("Could not find android block in the Android app Gradle file")
    return text[: android_block[0] + 1] + block + text[android_block[0] + 1 :]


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
    text = ensure_release_signing(text, kotlin)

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
            "\n            signingConfig = signingConfigs.getByName(\"chatProRelease\")\n"
            "            isMinifyEnabled = false\n"
            "            isShrinkResources = false\n"
            "            proguardFiles(getDefaultProguardFile(\"proguard-android-optimize.txt\"), \"proguard-rules.pro\")\n"
        )
    else:
        config = (
            "\n            signingConfig signingConfigs.chatProRelease\n"
            "            minifyEnabled false\n"
            "            shrinkResources false\n"
            "            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'\n"
        )
    text = text[: release[0] + 1] + config + body + text[release[1] :]
    app.write_text(text)

    shutil.copy2(Path("tool/proguard-rules.pro"), ANDROID / "app/proguard-rules.pro")
    print(
        f"Configured release signing, SDK compile 36/target 35/min 23, "
        f"minify/shrink disabled, ProGuard rules and desugaring in {app}"
    )


def configure_web_auth_callback():
    """Registers flutter_web_auth_2's CallbackActivity for
    chatpro://oauth-callback. The Custom Tab hands the redirect straight to
    this activity and the plugin returns it to Dart. It must run BEFORE
    configure_deep_link(): that function skips when "chatpro" is already in
    the manifest, so MainActivity does not get a second, competing filter
    for the same URI (Android would otherwise pick MainActivity and the
    plugin would never see the callback). Idempotent."""
    manifest_path = "android/app/src/main/AndroidManifest.xml"
    try:
        with open(manifest_path, "r", encoding="utf-8") as fh:
            text = fh.read()
    except FileNotFoundError:
        print("AndroidManifest.xml not found; web auth callback not configured")
        return
    if "flutter_web_auth_2.CallbackActivity" in text:
        print("Web auth callback activity already present")
        return
    block = """
        <activity
            android:name="com.linusu.flutter_web_auth_2.CallbackActivity"
            android:exported="true">
            <intent-filter android:label="flutter_web_auth_2">
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="chatpro" android:host="oauth-callback" />
            </intent-filter>
        </activity>
"""
    if "</application>" not in text:
        raise RuntimeError("generated manifest has no </application>")
    text = text.replace("</application>", block + "    </application>", 1)
    with open(manifest_path, "w", encoding="utf-8") as fh:
        fh.write(text)
    print("Configured flutter_web_auth_2 CallbackActivity for chatpro://oauth-callback")


def configure_deep_link():
    """Adds the chatpro://oauth-callback intent-filter used to return
    from browser-based Clerk Google sign-in. Idempotent."""
    manifest_path = "android/app/src/main/AndroidManifest.xml"
    try:
        with open(manifest_path, "r", encoding="utf-8") as fh:
            text = fh.read()
    except FileNotFoundError:
        print("AndroidManifest.xml not found; deep link not configured")
        return
    if "chatpro" in text:
        print("Deep link intent-filter already present")
        return
    intent_filter = """
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="chatpro" android:host="oauth-callback" />
            </intent-filter>"""
    marker = "</activity>"
    if marker not in text:
        print("MainActivity block not found; deep link not configured")
        return
    text = text.replace(marker, intent_filter + "\n        </activity>", 1)
    with open(manifest_path, "w", encoding="utf-8") as fh:
        fh.write(text)
    print("Configured chatpro://oauth-callback deep link")



def configure_flutter_gpu():
    """Enable Impeller + Flutter GPU for the liquid-glass renderer.

    `liquid_glass_renderer` draws real refraction through the Flutter GPU
    geometry pipeline. Without these flags the engine silently falls back to
    FakeGlass, which keeps the tint and the rim but loses refraction.

    Android reads them from the <application> tag as meta-data:
      io.flutter.embedding.android.EnableImpeller        (Impeller backend)
      io.flutter.embedding.android.EnableFlutterGPU      (Flutter GPU API)
      io.flutter.embedding.android.ImpellerBackend       = vulkan
    Vulkan is requested explicitly because the geometry pass needs a real
    driver; a device or emulator without one fails the probe instead of
    rendering a wrong-looking surface, and the app shows the FakeGlass chip.
    """
    manifest_path = ANDROID / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest_path.is_file():
        print("AndroidManifest.xml missing; Flutter GPU flags not configured")
        return
    text = manifest_path.read_text(encoding="utf-8")
    entries = (
        ("io.flutter.embedding.android.EnableImpeller", "true"),
        ("io.flutter.embedding.android.EnableFlutterGPU", "true"),
        ("io.flutter.embedding.android.ImpellerBackend", "vulkan"),
    )
    added = []
    for name, value in entries:
        if f'android:name="{name}"' in text:
            continue
        added.append(
            f'        <meta-data android:name="{name}" android:value="{value}" />'
        )
    if not added:
        print("Flutter GPU meta-data already present")
        return
    marker = "<application"
    start = text.index(marker)
    close = text.index(">", start) + 1
    text = text[:close] + "\n" + "\n".join(added) + text[close:]
    manifest_path.write_text(text, encoding="utf-8")
    print(f"Enabled Impeller/Flutter GPU (vulkan) in {manifest_path}")


def configure_ios_flutter_gpu():
    """Same switch for iOS: FLTEnableFlutterGPU in Info.plist.

    The iOS project is generated by `flutter create` on machines that build it,
    so this is a no-op when it does not exist and is idempotent when it does.
    """
    plist = IOS / "Runner" / "Info.plist"
    if not plist.is_file():
        print("iOS Info.plist missing; FLTEnableFlutterGPU not configured")
        return
    text = plist.read_text(encoding="utf-8")
    if "FLTEnableFlutterGPU" in text:
        print("FLTEnableFlutterGPU already present")
        return
    marker = "</dict>"
    if marker not in text:
        print("Info.plist has no closing dict; FLTEnableFlutterGPU not configured")
        return
    entry = "\t<key>FLTEnableFlutterGPU</key>\n\t<true/>\n"
    text = text.replace(marker, entry + marker, 1)
    plist.write_text(text, encoding="utf-8")
    print("Enabled FLTEnableFlutterGPU in Info.plist")


def main():
    configure_web_auth_callback()
    configure_deep_link()
    remove_google_services()
    configure_gradle_memory()
    configure_release_build()
    disable_broken_release_lint()
    force_plugin_compile_sdk()
    configure_flutter_gpu()
    configure_ios_flutter_gpu()


if __name__ == "__main__":
    main()
