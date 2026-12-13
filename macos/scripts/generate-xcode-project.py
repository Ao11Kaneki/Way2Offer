#!/usr/bin/env python3
"""Generate the native app + WidgetKit project without third-party tooling."""
from pathlib import Path
import hashlib
import json
import plistlib
import re

root = Path(__file__).resolve().parent.parent
project = root / 'Way2Offer.xcodeproj'
project.mkdir(exist_ok=True)
# Preserve the developer's team selection when adding new source files.
existing = project / 'project.pbxproj'
teams = re.findall(r'DEVELOPMENT_TEAM\s*=\s*"?([A-Z0-9]{10})"?;', existing.read_text()) if existing.exists() else []
team = teams[0] if teams else ''
objects = {}

def ident(key):
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()

def obj(key, text):
    value = ident(key)
    objects[value] = text
    return value

def quote(value):
    return json.dumps(str(value))

app_sources = sorted(root.glob('Sources/Way2Offer/**/*.swift'))
shared_sources = sorted(root.glob('Sources/Way2Offer/Domain/*.swift')) + [root / 'Sources/Way2Offer/Infrastructure/CompleteWidgetTaskIntent.swift']
widget_sources = sorted(root.glob('Widgets/*.swift'))
all_sources = sorted(set(app_sources + widget_sources))
file_refs = {}
for path in all_sources:
    relative = path.relative_to(root).as_posix()
    file_refs[path] = obj('file:' + relative, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quote(relative)}; sourceTree = SOURCE_ROOT;')

config_paths = ['Packaging/Info.plist', 'Packaging/Widgets-Info.plist', 'Packaging/App.entitlements', 'Packaging/Widgets.entitlements', 'README.md', 'Package.swift']
config_refs = []
for relative in config_paths:
    filetype = 'text.plist.entitlements' if relative.endswith('.entitlements') else 'text.plist.xml' if relative.endswith('.plist') else 'text'
    config_refs.append(obj('file:' + relative, f'isa = PBXFileReference; lastKnownFileType = {filetype}; path = {quote(relative)}; sourceTree = SOURCE_ROOT;'))
icon_ref = obj('file:icon', 'isa = PBXFileReference; lastKnownFileType = image.icns; path = Packaging/Way2Offer.icns; sourceTree = SOURCE_ROOT;')
config_refs.append(icon_ref)
icon_build = obj('build:icon', f'isa = PBXBuildFile; fileRef = {icon_ref};')
agent_ref = obj('file:agent-resources', 'isa = PBXFileReference; lastKnownFileType = folder; path = Sources/Way2Offer/Resources/InterviewAgent; sourceTree = SOURCE_ROOT;')
config_refs.append(agent_ref)
agent_build = obj('build:agent-resources', f'isa = PBXBuildFile; fileRef = {agent_ref};')
webassets_ref = obj('file:webassets-resources', 'isa = PBXFileReference; lastKnownFileType = folder; path = Sources/Way2Offer/Resources/WebAssets; sourceTree = SOURCE_ROOT;')
config_refs.append(webassets_ref)
webassets_build = obj('build:webassets-resources', f'isa = PBXBuildFile; fileRef = {webassets_ref};')
resources_phase = obj('resources:app', f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({icon_build},{agent_build},{webassets_build}); runOnlyForDeploymentPostprocessing = 0;')
widget_icon_build = obj('build:widget-icon', f'isa = PBXBuildFile; fileRef = {icon_ref};')
widget_resources_phase = obj('resources:widget', f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({widget_icon_build}); runOnlyForDeploymentPostprocessing = 0;')

app_product = obj('product:app', 'isa = PBXFileReference; explicitFileType = wrapper.application; path = Way2Offer.app; sourceTree = BUILT_PRODUCTS_DIR;')
widget_product = obj('product:widget', 'isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; path = Way2OfferWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR;')

def group(name, children):
    return obj('group:' + name, f'isa = PBXGroup; name = {quote(name)}; children = ({",".join(children)}); sourceTree = "<group>";')

source_groups = []
for name in ['App', 'Domain', 'Features', 'Infrastructure', 'UI']:
    paths = [p for p in app_sources if p.relative_to(root / 'Sources/Way2Offer').parts[0] == name]
    source_groups.append(group(name, [file_refs[p] for p in paths]))
app_group = group('Sources', source_groups)
widget_group = group('Widgets', [file_refs[p] for p in widget_sources])
products = group('Products', [app_product, widget_product])
main_group = group('Way2Offer', [app_group, widget_group, group('Configuration', config_refs), products])

def sources_phase(name, paths):
    refs = []
    for p in paths:
        refs.append(obj('build:' + name + ':' + str(p.relative_to(root)), f'isa = PBXBuildFile; fileRef = {file_refs[p]};'))
    return obj('sources:' + name, f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(refs)}); runOnlyForDeploymentPostprocessing = 0;')

app_sources_phase = sources_phase('app', app_sources)
widget_sources_phase = sources_phase('widget', shared_sources + widget_sources)
app_frameworks = obj('frameworks:app', 'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
widget_frameworks = obj('frameworks:widget', 'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
embed_file = obj('embed:file', f'isa = PBXBuildFile; fileRef = {widget_product}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy);}};')
embed_phase = obj('embed:phase', f'isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ({embed_file}); name = "Embed App Extensions"; runOnlyForDeploymentPostprocessing = 0;')

plist = plistlib.loads((root / 'Packaging/Info.plist').read_bytes())
version = plist['CFBundleShortVersionString']
build = plist['CFBundleVersion']

def configurations(name, base):
    refs = []
    for mode in ['Debug', 'Release']:
        values = dict(base)
        values.update({'SWIFT_OPTIMIZATION_LEVEL': '-Onone' if mode == 'Debug' else '-O', 'DEBUG_INFORMATION_FORMAT': 'dwarf' if mode == 'Debug' else 'dwarf-with-dsym'})
        if mode == 'Debug': values['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = 'DEBUG'
        else: values['CODE_SIGN_INJECT_BASE_ENTITLEMENTS'] = 'NO'
        if name == 'widget':
            values['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = ('DEBUG ' if mode == 'Debug' else '') + 'WAY2OFFER_WIDGET_EXTENSION'
        settings = ' '.join(f'{key} = {quote(value)};' for key, value in sorted(values.items()))
        refs.append(obj('config:' + name + mode, f'isa = XCBuildConfiguration; buildSettings = {{{settings}}}; name = {mode};'))
    return obj('configs:' + name, f'isa = XCConfigurationList; buildConfigurations = ({",".join(refs)}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')

common = {'SDKROOT': 'macosx', 'MACOSX_DEPLOYMENT_TARGET': '14.0', 'SWIFT_VERSION': '6.0', 'CODE_SIGN_STYLE': 'Manual', 'CODE_SIGN_IDENTITY': '-', 'DEVELOPMENT_TEAM': team, 'CURRENT_PROJECT_VERSION': build, 'MARKETING_VERSION': version, 'ENABLE_HARDENED_RUNTIME': 'YES'}
project_configs = configurations('project', {'CLANG_ENABLE_MODULES': 'YES', 'SDKROOT': 'macosx', 'MACOSX_DEPLOYMENT_TARGET': '14.0'})
app_configs = configurations('app', dict(common, PRODUCT_NAME='Way2Offer', EXECUTABLE_NAME='Way2Offer', PRODUCT_MODULE_NAME='Way2Offer', PRODUCT_BUNDLE_IDENTIFIER='app.way2offer.mac', INFOPLIST_FILE='Packaging/Info.plist', CODE_SIGN_ENTITLEMENTS='Packaging/App.entitlements', LD_RUNPATH_SEARCH_PATHS='$(inherited) @executable_path/../Frameworks'))
widget_configs = configurations('widget', dict(common, PRODUCT_NAME='Way2OfferWidgets', PRODUCT_MODULE_NAME='Way2OfferWidgets', PRODUCT_BUNDLE_IDENTIFIER='app.way2offer.mac.widgets', INFOPLIST_FILE='Packaging/Widgets-Info.plist', CODE_SIGN_ENTITLEMENTS='Packaging/Widgets.entitlements', APPLICATION_EXTENSION_API_ONLY='YES', SKIP_INSTALL='YES', ENABLE_APP_SANDBOX='YES', LD_RUNPATH_SEARCH_PATHS='$(inherited) @executable_path/../Frameworks @executable_path/../../../../Frameworks'))
app_target = ident('target:app')
widget_target = ident('target:widget')
project_id = ident('project')
proxy = obj('dependency:proxy', f'isa = PBXContainerItemProxy; containerPortal = {project_id}; proxyType = 1; remoteGlobalIDString = {widget_target}; remoteInfo = Way2OfferWidgets;')
dependency = obj('dependency:widget', f'isa = PBXTargetDependency; target = {widget_target}; targetProxy = {proxy};')
objects[widget_target] = f'isa = PBXNativeTarget; buildConfigurationList = {widget_configs}; buildPhases = ({widget_sources_phase},{widget_frameworks},{widget_resources_phase}); buildRules = (); dependencies = (); name = Way2OfferWidgets; productName = Way2OfferWidgets; productReference = {widget_product}; productType = "com.apple.product-type.app-extension";'
objects[app_target] = f'isa = PBXNativeTarget; buildConfigurationList = {app_configs}; buildPhases = ({app_sources_phase},{app_frameworks},{resources_phase},{embed_phase}); buildRules = (); dependencies = ({dependency}); name = Way2Offer; productName = Way2Offer; productReference = {app_product}; productType = "com.apple.product-type.application";'
objects[project_id] = f'isa = PBXProject; attributes = {{LastUpgradeCheck = 2700; TargetAttributes = {{{widget_target} = {{SystemCapabilities = {{com.apple.Sandbox = {{enabled = 1;}};}};}};}};}}; buildConfigurationList = {project_configs}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; knownRegions = (en, "zh-Hans", Base); mainGroup = {main_group}; productRefGroup = {products}; projectDirPath = ""; projectRoot = ""; targets = ({app_target},{widget_target});'
text = '// !$*UTF8*$!\n{archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'
text += '\n'.join(f'{key} = {{{value}}};' for key, value in sorted(objects.items()))
text += f'\n}}; rootObject = {project_id};}}\n'
(project / 'project.pbxproj').write_text(text)
schemes = project / 'xcshareddata/xcschemes'
schemes.mkdir(parents=True, exist_ok=True)
reference = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{app_target}" BuildableName="Way2Offer.app" BlueprintName="Way2Offer" ReferencedContainer="container:Way2Offer.xcodeproj"/>'
(schemes / 'Way2Offer.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{reference}</BuildActionEntry></BuildActionEntries></BuildAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
print(project)
