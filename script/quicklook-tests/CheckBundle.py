"""Validate the built app's QL document/type/signature/architecture integration."""
import pathlib, plistlib, subprocess, sys
app = pathlib.Path(sys.argv[1])
def info(bundle):
    return plistlib.loads((bundle/'Contents/Info.plist').read_bytes())

def check_entitlements(bundle, arch):
    # Inspect the signed slice, not the source entitlements file. Xcode can
    # inject additional permissions when it signs the final product.
    result = subprocess.run(
        ['codesign', '--display', '--arch', arch, '--entitlements', '-', '--xml', str(bundle)],
        capture_output=True, check=True)
    permissions = plistlib.loads(result.stdout) if result.stdout.strip() else {}
    label = f'{bundle.name} ({arch})'
    if not isinstance(permissions, dict):
        raise SystemExit(f'{label}: invalid entitlements')
    if permissions.get('com.apple.security.get-task-allow', False) is not False:
        raise SystemExit(f'{label}: get-task-allow must be disabled for distribution')
    if bundle.suffix == '.appex':
        for key in ('com.apple.security.app-sandbox', 'com.apple.security.files.user-selected.read-only'):
            if permissions.get(key) is not True:
                raise SystemExit(f'{label}: missing {key}')
        if permissions.get('com.apple.security.files.user-selected.read-write'):
            raise SystemExit(f'{label}: Quick Look must only request read access')
    print('PASS:', label, 'release entitlements')

def check_localizations(bundle):
    keys = {'ArchiveUnavailable', 'UnsupportedArchive', 'UnsupportedExtension', 'NoImagePages',
            'ArchiveReadFailed', 'PageOutOfRange', 'ArchiveChanged', 'UnreadablePage',
            'NoReadableCover', 'PageNumber'}
    tables = {}
    for language in ('en', 'ja'):
        path = bundle/'Contents/Resources'/(language+'.lproj')/'QuickLook.strings'
        table = plistlib.loads(subprocess.check_output(['plutil', '-convert', 'xml1', '-o', '-', str(path)]))
        assert keys <= table.keys(), (path, 'missing translations', keys - table.keys())
        assert all(table[key] and table[key] != key for key in keys), (path, 'empty or untranslated key')
        assert table['PageNumber'].count('%lu') == 1, (path, 'page number format')
        tables[language] = table
    assert all(tables['ja'][key] != tables['en'][key] for key in keys), (bundle.name, 'untranslated strings')
    print('PASS:', bundle.name, 'English and Japanese archive errors and page labels')
main = info(app)
sdk27 = main['DTSDKName'].startswith('macosx27') and '--release' not in sys.argv[2:]
imports = {d['UTTypeIdentifier']: d for d in main['UTImportedTypeDeclarations']}
for ext, uti in [('cbz','cx.c3.cbz-archive'), ('cbr','cx.c3.cbr-archive'), ('rar','com.rarlab.rar-archive')]:
    assert ext in imports[uti]['UTTypeTagSpecification']['public.filename-extension'], (ext, uti)
for ext, uti in [('zip','public.zip-archive'), ('rar','com.rarlab.rar-archive')]:
    doc = next(d for d in main['CFBundleDocumentTypes'] if ext in d.get('CFBundleTypeExtensions', []))
    assert uti in doc['LSItemContentTypes'], (ext, 'document type mismatch')
    assert doc['CFBundleTypeIconFile'] == 'doc_'+ext, (ext, 'document icon changed')
    assert doc['LSHandlerRank'] == 'Alternate', (ext, 'handler priority changed')
required = {'cx.c3.cbz-archive','cx.c3.cbr-archive','public.zip-archive','com.rarlab.rar-archive','org.7-zip.7-zip-archive','jp.coo.cooViewer.lha-archive','public.tar-archive','org.gnu.gnu-zip-tar-archive','public.tar-bzip2-archive','org.tukaani.tar-xz-archive','public.cpio-archive','com.sun.java-archive'}
for name, point in [('cooViewerThumbnail','thumbnail'),('cooViewerPreview','preview')]:
    bundle = app/'Contents/PlugIns'/(name+'.appex')
    d = info(bundle); e = d['NSExtension']
    check_localizations(bundle)
    assert d['CFBundleShortVersionString'] == main['CFBundleShortVersionString']
    assert d['CFBundleVersion'] == main['CFBundleVersion']
    assert d['LSMinimumSystemVersion'] == ('12.0' if sdk27 else '10.15')
    if point == 'preview': assert not e['NSExtensionAttributes'].get('QLIsDataBasedPreview', False)
    assert e['NSExtensionPointIdentifier'] == 'com.apple.quicklook.'+point
    types = set(e['NSExtensionAttributes']['QLSupportedContentTypes'])
    assert required <= types
    assert not types.intersection({'public.archive','public.data','public.image','com.adobe.pdf'})
    print('PASS:', name, 'extended archive UTType declarations and OS boundary')
assert main['LSMinimumSystemVersion'] == ('12.0' if sdk27 else '10.14')
for bundle in [app] + sorted((app/'Contents/PlugIns').glob('*.appex')):
    d = info(bundle)
    arches = subprocess.check_output(['lipo','-archs',str(bundle/'Contents/MacOS'/d['CFBundleExecutable'])], text=True).split()
    assert set(arches) == {'arm64','x86_64'}, (bundle.name, arches)
    subprocess.run(['codesign','--verify','--deep','--strict',str(bundle)], check=True)
    signature = subprocess.run(['codesign','-dvv',str(bundle)], capture_output=True, text=True, check=True).stderr
    assert 'Signature=adhoc' in signature and 'TeamIdentifier=not set' in signature
    if '--release' in sys.argv[2:] or '--check-entitlements' in sys.argv[2:]:
        for arch in arches:
            check_entitlements(bundle, arch)
    print('PASS:', bundle.name, 'Universal binary and strict ad hoc signature')
print('PASS: app document icons, Alternate rank, imported types and minimum macOS', main['LSMinimumSystemVersion'])
