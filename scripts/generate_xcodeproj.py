#!/usr/bin/env python3
"""Writes SlapMyMac.xcodeproj from the files on disk. Run after adding or removing files."""
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "SlapMyMac.xcodeproj"

# Platform-independent sources are listed in Package.swift; tests compile them
# directly, plus the AVFoundation helpers covered by the macOS-only tests.
TEST_SOURCE_EXCLUDES = {
    "Audio/AudioPlaybackEngine.swift", "Detection/MicrophoneDetectionSource.swift",
    "Detection/MotionSensorSource.swift",
    "Services/LoginItemManager.swift", "Services/SleepWakeManager.swift",
    "Services/SystemServices.swift", "Utilities/SystemInfo.swift",
}


def uid(key):
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()


def q(value):
    text = str(value)
    if text and all(c.isalnum() or c in "._/" for c in text):
        return text
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def fmt(value, indent):
    pad = "\t" * indent
    if isinstance(value, dict):
        inner = "".join(f"{pad}\t{q(k)} = {fmt(v, indent + 1)};\n" for k, v in value.items())
        return "{\n" + inner + pad + "}"
    if isinstance(value, list):
        inner = "".join(f"{pad}\t{fmt(v, indent + 1)},\n" for v in value)
        return "(\n" + inner + pad + ")"
    return q(value)


objects = {}


def add(key, isa, **fields):
    identifier = uid(key)
    assert identifier not in objects, key
    objects[identifier] = {"isa": isa, **fields}
    return identifier


FILE_TYPES = {".swift": "sourcecode.swift", ".plist": "text.plist.xml",
              ".entitlements": "text.plist.entitlements", ".xcassets": "folder.assetcatalog",
              ".md": "net.daringfireball.markdown", ".sh": "text.script.sh", ".png": "image.png"}


def file_ref(path):
    rel = path.relative_to(ROOT).as_posix()
    return add("file:" + rel, "PBXFileReference", lastKnownFileType=FILE_TYPES[path.suffix],
               path=path.name, sourceTree="<group>")


refs = {}


def group(directory):
    children = []
    for entry in sorted(directory.iterdir(), key=lambda p: (p.is_file(), p.name)):
        if entry.name.startswith("."):
            continue
        if entry.is_dir() and entry.suffix != ".xcassets":
            children.append(group(entry))
        elif entry.suffix in FILE_TYPES:
            refs[entry.relative_to(ROOT).as_posix()] = file_ref(entry)
            children.append(refs[entry.relative_to(ROOT).as_posix()])
    rel = directory.relative_to(ROOT).as_posix()
    return add("group:" + rel, "PBXGroup", children=children, path=directory.name, sourceTree="<group>")


def build_files(target, paths):
    return [add(f"build:{target}:{p}", "PBXBuildFile", fileRef=refs[p]) for p in paths]


def phase(target, isa, files):
    return add(f"phase:{target}:{isa}", isa, buildActionMask="2147483647", files=files,
               runOnlyForDeploymentPostprocessing="0")


def configurations(owner, debug, release):
    ids = [add(f"config:{owner}:{name}", "XCBuildConfiguration", buildSettings=settings, name=name)
           for name, settings in (("Debug", debug), ("Release", release))]
    return add(f"configlist:{owner}", "XCConfigurationList", buildConfigurations=ids,
               defaultConfigurationIsVisible="0", defaultConfigurationName="Release")


def main():
    top = [group(ROOT / name) for name in ("Sources", "Resources", "Tests")]
    for name in ("README.md", "BUILD_INSTRUCTIONS.md", "build.sh"):
        if (ROOT / name).exists():
            top.append(file_ref(ROOT / name))

    app_product = add("product:app", "PBXFileReference", explicitFileType="wrapper.application",
                      includeInIndex="0", path="Slap My Mac.app", sourceTree="BUILT_PRODUCTS_DIR")
    test_product = add("product:tests", "PBXFileReference", explicitFileType="wrapper.cfbundle",
                       includeInIndex="0", path="SlapMyMacTests.xctest", sourceTree="BUILT_PRODUCTS_DIR")
    products = add("group:Products", "PBXGroup", children=[app_product, test_product],
                   name="Products", sourceTree="<group>")
    main_group = add("group:main", "PBXGroup", children=top + [products], sourceTree="<group>")

    sources = sorted(p for p in refs if p.startswith("Sources/") and p.endswith(".swift"))
    tests = sorted(p for p in refs if p.startswith("Tests/") and p.endswith(".swift"))
    shared = [p for p in sources
              if not p.startswith(("Sources/App/", "Sources/Views/"))
              and p[len("Sources/"):] not in TEST_SOURCE_EXCLUDES]

    project_common = {
        "ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
        "MACOSX_DEPLOYMENT_TARGET": "14.0", "SDKROOT": "macosx", "SWIFT_VERSION": "5.0",
    }
    project_configs = configurations(
        "project",
        {**project_common, "DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES",
         "GCC_OPTIMIZATION_LEVEL": "0", "ONLY_ACTIVE_ARCH": "YES",
         "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG", "SWIFT_OPTIMIZATION_LEVEL": "-Onone"},
        {**project_common, "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "ONLY_ACTIVE_ARCH": "NO",
         "SWIFT_COMPILATION_MODE": "wholemodule"})

    signing = {"CODE_SIGN_IDENTITY": "-", "CODE_SIGN_STYLE": "Automatic", "DEVELOPMENT_TEAM": ""}
    app_settings = {
        **signing,
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        "CODE_SIGN_ENTITLEMENTS": "Resources/SlapMyMac.entitlements",
        "COMBINE_HIDPI_IMAGES": "YES", "CURRENT_PROJECT_VERSION": "1",
        "ENABLE_HARDENED_RUNTIME": "YES", "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": "Resources/Info.plist",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks"],
        "MARKETING_VERSION": "1.2.0", "PRODUCT_BUNDLE_IDENTIFIER": "com.slapmymac.SlapMyMac",
        "PRODUCT_NAME": "Slap My Mac", "PRODUCT_MODULE_NAME": "SlapMyMac",
    }
    test_settings = {
        **signing, "CURRENT_PROJECT_VERSION": "1", "GENERATE_INFOPLIST_FILE": "YES",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks",
                                    "@loader_path/../Frameworks"],
        "MARKETING_VERSION": "1.2.0", "PRODUCT_BUNDLE_IDENTIFIER": "com.slapmymac.SlapMyMacTests",
        "PRODUCT_NAME": "$(TARGET_NAME)",
    }

    app_target = add(
        "target:app", "PBXNativeTarget",
        buildConfigurationList=configurations("app", app_settings, app_settings),
        buildPhases=[
            phase("app", "PBXSourcesBuildPhase", build_files("app", sources)),
            phase("app", "PBXFrameworksBuildPhase", []),
            phase("app", "PBXResourcesBuildPhase",
                  build_files("app", ["Resources/Assets.xcassets"])),
        ],
        buildRules=[], dependencies=[], name="SlapMyMac", productName="SlapMyMac",
        productReference=app_product, productType="com.apple.product-type.application")
    test_target = add(
        "target:tests", "PBXNativeTarget",
        buildConfigurationList=configurations("tests", test_settings, test_settings),
        buildPhases=[
            phase("tests", "PBXSourcesBuildPhase", build_files("tests", shared + tests)),
            phase("tests", "PBXFrameworksBuildPhase", []),
        ],
        buildRules=[], dependencies=[], name="SlapMyMacTests", productName="SlapMyMacTests",
        productReference=test_product, productType="com.apple.product-type.bundle.unit-test")

    root = add(
        "project", "PBXProject",
        attributes={"BuildIndependentTargetsInParallel": "1", "LastSwiftUpdateCheck": "1600",
                    "LastUpgradeCheck": "1600"},
        buildConfigurationList=project_configs, compatibilityVersion="Xcode 14.0",
        developmentRegion="en", hasScannedForEncodings="0", knownRegions=["en", "Base"],
        mainGroup=main_group, productRefGroup=products, projectDirPath="", projectRoot="",
        targets=[app_target, test_target])

    document = {"archiveVersion": "1", "classes": {}, "objectVersion": "56",
                "objects": dict(sorted(objects.items(), key=lambda kv: (kv[1]["isa"], kv[0]))),
                "rootObject": root}
    PROJECT.mkdir(exist_ok=True)
    (PROJECT / "project.pbxproj").write_text("// !$*UTF8*$!\n" + fmt(document, 0) + "\n")

    def reference(target, product, name):
        return (f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" '
                f'BuildableName="{product}" BlueprintName="{name}" '
                f'ReferencedContainer="container:SlapMyMac.xcodeproj"/>')

    app_ref = reference(app_target, "Slap My Mac.app", "SlapMyMac")
    test_ref = reference(test_target, "SlapMyMacTests.xctest", "SlapMyMacTests")
    scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.7">
   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
            {app_ref}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
      <Testables>
         <TestableReference skipped="NO">
            {test_ref}
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         {app_ref}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         {app_ref}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration="Debug"/>
   <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
'''
    schemes = PROJECT / "xcshareddata/xcschemes"
    schemes.mkdir(parents=True, exist_ok=True)
    (schemes / "SlapMyMac.xcscheme").write_text(scheme)
    workspace = PROJECT / "project.xcworkspace"
    workspace.mkdir(exist_ok=True)
    (workspace / "contents.xcworkspacedata").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n<Workspace version="1.0">\n'
        '   <FileRef location="self:"/>\n</Workspace>\n')
    print(f"{len(sources)} app sources, {len(shared)} shared + {len(tests)} test sources")


if __name__ == "__main__":
    main()
