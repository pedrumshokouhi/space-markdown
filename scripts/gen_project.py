#!/usr/bin/env python3
"""Writes the Xcode project, Info.plists and entitlements.

NAME is the project and target name; TITLE is what people see. After changing them, run this again.
Swift files are picked up from their folders, so adding one needs no regeneration."""
import hashlib, os, plistlib

NAME = "SpaceMarkdown"
TITLE = "Space Markdown"
BUNDLE_ID = "com.pedrumshokouhi.spacemarkdown"
VERSION, BUILD = "1.0", "1"
TEAM = "RMZ2B524CF"
APP_GROUP = f"{TEAM}.com.pedrumshokouhi.spacemarkdown"   # Preferences.suite in Shared/
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# ---- File types ---------------------------------------------------------------

MARKDOWN = "net.daringfireball.markdown"
PLAIN = ["md", "markdown"]          # macOS knows these two
EXTRA = {   # id suffix: (description, extensions)
    "markdown": ("Markdown document", ["mdown", "mdwn", "mkd", "mkdn", "mkdown"]),
    "mdx": ("MDX document", ["mdx"]),
    "rmarkdown": ("R Markdown document", ["rmd"]),
    "quarto": ("Quarto document", ["qmd"]),
    "markdoc": ("Markdoc document", ["mdoc"]),
    "mdc": ("MDC document", ["mdc"]),
    "livemd": ("Livebook document", ["livemd"]),
    "mermaid": ("Mermaid diagram", ["mmd", "mermaid"]),
}
# Other apps claim Markdown under their own identifiers; list them so the preview still applies.
OTHERS = ["public.markdown", "net.ia.markdown", "org.quarto.qmarkdown", "org.rstudio.rmarkdown"]
EXTRA_IDS = [f"{BUNDLE_ID}.{k}" for k in EXTRA]
ALL_TYPES = [MARKDOWN] + OTHERS + EXTRA_IDS

def imported(identifier, description, extensions, parent="public.plain-text"):
    return {"UTTypeIdentifier": identifier, "UTTypeDescription": description, "UTTypeConformsTo": [parent],
            "UTTypeTagSpecification": {"public.filename-extension": extensions}}

def write_plist(path, value):
    with open(os.path.join(ROOT, path), "wb") as f:
        plistlib.dump(value, f)

write_plist("App/Info.plist", {
    "CFBundleName": TITLE,
    "CFBundleDisplayName": TITLE,
    "CFBundleDocumentTypes": [{
        "CFBundleTypeName": "Markdown document", "CFBundleTypeRole": "Editor", "LSHandlerRank": "Alternate",
        "NSDocumentClass": "MarkdownDocument", "LSItemContentTypes": ALL_TYPES,
    }],
    "UTImportedTypeDeclarations": [imported(MARKDOWN, "Markdown document", PLAIN)]
        + [imported(f"{BUNDLE_ID}.{k}", d, e, MARKDOWN if k == "markdown" else "public.plain-text")
           for k, (d, e) in EXTRA.items()],
})
write_plist("Preview/Info.plist", {
    "NSExtension": {
        "NSExtensionPointIdentifier": "com.apple.quicklook.preview",
        "NSExtensionPrincipalClass": "$(PRODUCT_MODULE_NAME).PreviewViewController",
        "NSExtensionAttributes": {"QLSupportedContentTypes": ALL_TYPES, "QLSupportsSearchableItems": False},
    },
})
write_plist("App/App.entitlements", {"com.apple.security.application-groups": [APP_GROUP]})
write_plist("Preview/Preview.entitlements", {
    "com.apple.security.app-sandbox": True,
    "com.apple.security.application-groups": [APP_GROUP],
    "com.apple.security.files.user-selected.read-only": True,
    # WKWebView will not start in a sandbox without this. The page itself is locked
    # down by its content security policy, which allows no network loads by default.
    "com.apple.security.network.client": True,
    # Lets a preview show the images that sit next to the document.
    "com.apple.security.temporary-exception.files.home-relative-path.read-only": ["/"],
    "com.apple.security.temporary-exception.files.absolute-path.read-only": ["/Volumes/", "/private/tmp/"],
})

# ---- Project ------------------------------------------------------------------

def uid(key):
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()

def q(v):
    if isinstance(v, list):
        return "(" + "".join(f"{q(x)}, " for x in v) + ")"
    s = str(v)
    if s and all(c.isalnum() or c in "._/" for c in s):
        return s
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'

objects = {}
def obj(key, isa, body):
    i = uid(key)
    objects[i] = f"\t\t{i} = {{isa = {isa}; {body} }};"
    return i

def settings(d):
    return "".join(f"{k} = {q(v)}; " for k, v in sorted(d.items()))

def config_list(key, base, debug=None, release=None):
    ids = [obj(f"{key}.{n}", "XCBuildConfiguration",
               f"buildSettings = {{ {settings({**base, **(extra or {})})}}}; name = {n};")
           for n, extra in (("Debug", debug), ("Release", release))]
    return obj(f"{key}.list", "XCConfigurationList",
               f"buildConfigurations = {q(ids)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;")

project_id = uid("project")
APP, EXT = NAME, f"{NAME}Preview"
folders = {f: obj(f"group.{f}", "PBXFileSystemSynchronizedRootGroup",
                  f"explicitFileTypes = {{}}; explicitFolders = (); path = {f}; sourceTree = \"<group>\";")
           for f in ("App", "Preview", "Shared")}

# Info.plist and entitlements are build inputs, not resources.
for folder, target in (("App", APP), ("Preview", EXT)):
    ent = "App.entitlements" if folder == "App" else "Preview.entitlements"
    exc = obj(f"exc.{folder}", "PBXFileSystemSynchronizedBuildFileExceptionSet",
              f"membershipExceptions = (Info.plist, {ent}, ); target = {uid('target.' + target)};")
    i = folders[folder]
    objects[i] = objects[i].replace("explicitFileTypes", f"exceptions = ({exc}, ); explicitFileTypes")

# The renderer is a folder reference, so its layout survives into the bundle.
web = obj("web", "PBXFileReference", "lastKnownFileType = folder; path = Web; sourceTree = \"<group>\";")

products = {}
targets = []
for name, folder, kind, bundle, extra in (
    (APP, "App", "app", BUNDLE_ID, {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "CODE_SIGN_ENTITLEMENTS": "App/App.entitlements",
        "INFOPLIST_FILE": "App/Info.plist",
        "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.productivity",
        "INFOPLIST_KEY_NSHumanReadableCopyright": "© 2026 Pedrum Shokouhi",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks"],
    }),
    (EXT, "Preview", "extension", f"{BUNDLE_ID}.preview", {
        "CODE_SIGN_ENTITLEMENTS": "Preview/Preview.entitlements",
        "INFOPLIST_FILE": "Preview/Info.plist",
        "INFOPLIST_KEY_CFBundleDisplayName": f"{TITLE} Preview",
        "SKIP_INSTALL": "YES",
        "APPLICATION_EXTENSION_API_ONLY": "YES",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks", "@executable_path/../../../../Frameworks"],
    }),
):
    wrapper, ext = ("wrapper.application", ".app") if kind == "app" else ("wrapper.app-extension", ".appex")
    product = obj(f"product.{name}", "PBXFileReference",
                  f"explicitFileType = {q(wrapper)}; includeInIndex = 0; path = {q((TITLE if kind == 'app' else name) + ext)}; sourceTree = BUILT_PRODUCTS_DIR;")
    products[name] = product
    web_build = obj(f"webbuild.{name}", "PBXBuildFile", f"fileRef = {web};")
    phases = [
        obj(f"src.{name}", "PBXSourcesBuildPhase", "buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;"),
        obj(f"fw.{name}", "PBXFrameworksBuildPhase", "buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;"),
        obj(f"res.{name}", "PBXResourcesBuildPhase", f"buildActionMask = 2147483647; files = ({web_build}, ); runOnlyForDeploymentPostprocessing = 0;"),
    ]
    deps = []
    if kind == "app":
        embed = obj("embedfile", "PBXBuildFile",
                    f"fileRef = {uid('product.' + EXT)}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }};")
        phases.append(obj("embed", "PBXCopyFilesBuildPhase",
            f"buildActionMask = 2147483647; dstPath = \"\"; dstSubfolderSpec = 13; files = ({embed}, ); name = \"Embed Extensions\"; runOnlyForDeploymentPostprocessing = 0;"))
        proxy = obj("proxy", "PBXContainerItemProxy",
                    f"containerPortal = {project_id}; proxyType = 1; remoteGlobalIDString = {uid('target.' + EXT)}; remoteInfo = {q(EXT)};")
        deps.append(obj("dep", "PBXTargetDependency", f"target = {uid('target.' + EXT)}; targetProxy = {proxy};"))
    cfg = config_list(name, {
        "CODE_SIGN_STYLE": "Automatic", "GENERATE_INFOPLIST_FILE": "YES", "ENABLE_HARDENED_RUNTIME": "YES",
        "INFOPLIST_KEY_ITSAppUsesNonExemptEncryption": "NO",
        "PRODUCT_BUNDLE_IDENTIFIER": bundle, "PRODUCT_NAME": TITLE if kind == "app" else name, **extra,
    })
    product_type = "com.apple.product-type.application" if kind == "app" else "com.apple.product-type.app-extension"
    targets.append(obj(f"target.{name}", "PBXNativeTarget",
        f"buildConfigurationList = {cfg}; buildPhases = {q(phases)}; buildRules = (); dependencies = {q(deps)}; "
        f"fileSystemSynchronizedGroups = ({folders[folder]}, {folders['Shared']}, ); name = {q(name)}; "
        f"productName = {q(name)}; productReference = {product}; productType = {q(product_type)};"))

product_group = obj("products", "PBXGroup", f"children = {q(list(products.values()))}; name = Products; sourceTree = \"<group>\";")
main_group = obj("main", "PBXGroup", f"children = {q(list(folders.values()) + [web, product_group])}; sourceTree = \"<group>\";")

common = {
    "SDKROOT": "macosx", "MACOSX_DEPLOYMENT_TARGET": "14.0", "SWIFT_VERSION": "6.0",
    "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor", "SWIFT_APPROACHABLE_CONCURRENCY": "YES",
    "CLANG_ENABLE_MODULES": "YES", "ALWAYS_SEARCH_USER_PATHS": "NO",
    "MARKETING_VERSION": VERSION, "CURRENT_PROJECT_VERSION": BUILD, "DEVELOPMENT_TEAM": TEAM,
}
project_cfg = config_list("project", common,
    debug={"ONLY_ACTIVE_ARCH": "YES", "SWIFT_OPTIMIZATION_LEVEL": "-Onone", "ENABLE_TESTABILITY": "YES",
           "DEBUG_INFORMATION_FORMAT": "dwarf", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)"},
    release={"SWIFT_COMPILATION_MODE": "wholemodule", "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym"})
obj("project", "PBXProject",
    f"attributes = {{ BuildIndependentTargetsInParallel = 1; LastUpgradeCheck = 2720; }}; buildConfigurationList = {project_cfg}; "
    f"developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base, ); mainGroup = {main_group}; "
    f"preferredProjectObjectVersion = 77; productRefGroup = {product_group}; projectDirPath = \"\"; projectRoot = \"\"; targets = {q(targets)};")

project_dir = os.path.join(ROOT, f"{NAME}.xcodeproj")
os.makedirs(os.path.join(project_dir, "xcshareddata", "xcschemes"), exist_ok=True)
with open(os.path.join(project_dir, "project.pbxproj"), "w") as f:
    f.write("// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 77;\n\tobjects = {\n"
            + "\n".join(objects.values()) + f"\n\t}};\n\trootObject = {project_id};\n}}\n")

ref = (f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{uid("target." + APP)}" '
       f'BuildableName="{TITLE}.app" BlueprintName="{APP}" ReferencedContainer="container:{NAME}.xcodeproj"/>')
with open(os.path.join(project_dir, "xcshareddata", "xcschemes", f"{NAME}.xcscheme"), "w") as f:
    f.write(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2720" version="1.7">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
    <BuildActionEntries><BuildActionEntry buildForRunning="YES" buildForArchiving="YES">{ref}</BuildActionEntry></BuildActionEntries>
  </BuildAction>
  <LaunchAction buildConfiguration="Debug"><BuildableProductRunnable>{ref}</BuildableProductRunnable></LaunchAction>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
print(f"wrote {NAME}.xcodeproj")
