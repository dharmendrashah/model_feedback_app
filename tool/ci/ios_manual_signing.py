#!/usr/bin/env python3
"""Switch the Runner target's Release configuration to manual signing for CI.

The project is committed with automatic signing, which needs an Apple ID on the machine. CI has none and signs
with the distribution certificate and provisioning profile it imports. The edit stays on the runner.

Usage: ios_manual_signing.py <team id> <provisioning profile name>
"""
import re
import sys

team, profile = sys.argv[1], sys.argv[2]
path = "ios/Runner.xcodeproj/project.pbxproj"
src = open(path).read()
blocks = re.split(r"(?=\n\t\t[0-9A-F]{24} /\* [A-Za-z]+ \*/ = \{\n\t\t\tisa = XCBuildConfiguration;)", src)
hit = 0
for i, b in enumerate(blocks):
    if "PRODUCT_BUNDLE_IDENTIFIER = com.elitale.yolotest;" in b and "\t\t\tname = Release;" in b:
        assert "DEVELOPMENT_TEAM = " in b, "Runner Release block has no DEVELOPMENT_TEAM"
        b = re.sub(r"DEVELOPMENT_TEAM = [^;]+;", f"DEVELOPMENT_TEAM = {team};", b)
        b = b.replace(
            "\t\t\t\tDEVELOPMENT_TEAM",
            "\t\t\t\tCODE_SIGN_STYLE = Manual;\n"
            "\t\t\t\t\"CODE_SIGN_IDENTITY[sdk=iphoneos*]\" = \"iPhone Distribution\";\n"
            f"\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = \"{profile}\";\n"
            "\t\t\t\tDEVELOPMENT_TEAM",
            1,
        )
        blocks[i] = b
        hit += 1
assert hit == 1, f"expected one Runner Release block, found {hit}"
open(path, "w").write("".join(blocks))
print("Runner Release now signs manually with profile:", profile)
