#!/usr/bin/env python3
"""Generate an opt-in Xcode project; never modify or install the base app."""
from pathlib import Path
import plistlib
import shutil

BASE = "iGenticDiagnostics.xcodeproj"
PREVIEW = "iGenticDiagnosticsMLX.xcodeproj"
SCHEME = "iGenticDiagnostics.xcscheme"


def replace_exact(text, old, new, count=1):
    if text.count(old) != count:
        raise ValueError(f"Xcode project layout changed: {old[:80]}")
    return text.replace(old, new)


def render_project(text):
    """Strictly adapt the known first-party project layout, fail on drift."""
    if "C4000000000000000000000" in text or "IGENTIC_LOCAL_MLX_PREVIEW" in text:
        raise ValueError("unexpected existing preview identifiers")
    changes = [
        ('/* End PBXBuildFile section */',
         '\t\tC40000000000000000000001 /* MLXProbe in Frameworks */ = {isa = PBXBuildFile; productRef = C40000000000000000000002 /* MLXProbe */; };\n/* End PBXBuildFile section */', 1),
        ('A10000000000000000000003 /* iGenticApp in Frameworks */,',
         'A10000000000000000000003 /* iGenticApp in Frameworks */,\n\t\t\t\tC40000000000000000000001 /* MLXProbe in Frameworks */,', 1),
        ('A10000000000000000000004 /* iGenticApp */,',
         'A10000000000000000000004 /* iGenticApp */,\n\t\t\t\tC40000000000000000000002 /* MLXProbe */,', 1),
        ('A10000000000000000000010 /* XCLocalSwiftPackageReference "ios" */,',
         'A10000000000000000000010 /* XCLocalSwiftPackageReference "ios" */,\n\t\t\t\tC40000000000000000000003 /* XCLocalSwiftPackageReference "MLXModelLab" */,', 1),
        ('/* End XCLocalSwiftPackageReference section */',
         '\t\tC40000000000000000000003 /* XCLocalSwiftPackageReference "MLXModelLab" */ = {\n\t\t\tisa = XCLocalSwiftPackageReference;\n\t\t\trelativePath = ../../Tools/MLXModelLab;\n\t\t};\n/* End XCLocalSwiftPackageReference section */', 1),
        ('/* End XCSwiftPackageProductDependency section */',
         '\t\tC40000000000000000000002 /* MLXProbe */ = {\n\t\t\tisa = XCSwiftPackageProductDependency;\n\t\t\tpackage = C40000000000000000000003 /* XCLocalSwiftPackageReference "MLXModelLab" */;\n\t\t\tproductName = MLXProbe;\n\t\t};\n/* End XCSwiftPackageProductDependency section */', 1),
        ('PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnostics;',
         'PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnostics.mlxpreview;\n\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) IGENTIC_LOCAL_MLX_PREVIEW";', 2),
        ('PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnosticsUITests;',
         'PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnosticsUITests.mlxpreview;', 2),
        ('INFOPLIST_FILE = iGenticDiagnostics/Info.plist;',
         f'INFOPLIST_FILE = {PREVIEW}/PreviewInfo.plist;', 2),
    ]
    for old, new, count in changes:
        text = replace_exact(text, old, new, count)
    return text


def prepare(root):
    directory = root / "app" / "iGenticDiagnostics"
    base, output = directory / BASE, directory / PREVIEW
    project = render_project((base / "project.pbxproj").read_text(encoding="utf-8"))
    scheme = (base / "xcshareddata" / "xcschemes" / SCHEME).read_text(encoding="utf-8")
    scheme = replace_exact(scheme, f"container:{BASE}", f"container:{PREVIEW}", 4)
    with (directory / "iGenticDiagnostics" / "Info.plist").open("rb") as handle:
        info = plistlib.load(handle)
    info["CFBundleDisplayName"] = "iGentic MLX Preview"
    # Never compete for the production handoff URL scheme.
    info.pop("CFBundleURLTypes", None)
    # mkdir fails even for an existing symlink; never overwrite a local project.
    output.mkdir()
    try:
        (output / "project.pbxproj").write_text(project, encoding="utf-8")
        (output / "PreviewInfo.plist").write_bytes(plistlib.dumps(info))
        schemes = output / "xcshareddata" / "xcschemes"
        schemes.mkdir(parents=True)
        (schemes / SCHEME).write_text(scheme, encoding="utf-8")
    except BaseException:
        shutil.rmtree(output)
        raise
    return output


if __name__ == "__main__":
    print(prepare(Path(__file__).resolve().parents[1]))
