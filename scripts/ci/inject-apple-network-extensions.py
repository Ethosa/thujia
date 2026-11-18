#!/usr/bin/env python3
"""Idempotently add Packet Tunnel appex targets to Flutter iOS/macOS Xcode projects."""
from __future__ import annotations

import hashlib
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
CORES = (
    "singbox",
    "xray",
    "mihomo",
    "awg",
    "trusttunnel",
    "olcrtc",
    "mieru",
    "qwdtt",
)
BUNDLE_PREFIX = "com.vpnmastery.vpn_mastery.tunnel"
MARKER = "ThujiaPacketTunnel"


def uid(*parts: str) -> str:
    h = hashlib.md5(("thujia-ne:" + ":".join(parts)).encode()).hexdigest().upper()
    return h[:24]


def tname(core: str) -> str:
    return f"ThujiaTunnel{core.title().replace('Trusttunnel', 'TrustTunnel')}"


def write_core_plists(dest: pathlib.Path) -> None:
    template = (ROOT / "app/apple/PacketTunnel/Info.plist.template").read_text(
        encoding="utf-8"
    )
    dest.mkdir(parents=True, exist_ok=True)
    for core in CORES:
        (dest / f"Info-{core}.plist").write_text(
            template.replace("CORE_ID_PLACEHOLDER", core), encoding="utf-8"
        )


def insert_before(pbx: str, marker: str, block: str) -> str:
    if marker not in pbx:
        raise SystemExit(f"marker not found: {marker!r}")
    return pbx.replace(marker, block + marker, 1)


def inject(
    pbx_path: pathlib.Path,
    *,
    platform: str,
    plist_dir: pathlib.Path,
    project_id: str,
    runner_target: str,
    runner_sources: str,
    products_group: str,
    root_group: str,
    embed_after: str,
    targets_after: str,
    entitlements: str,
    extra_build_settings: str,
    product_comment: str,
) -> None:
    pbx = pbx_path.read_text(encoding="utf-8")
    if MARKER in pbx:
        print(f"already injected: {pbx_path}")
        return
    write_core_plists(plist_dir)

    plugin_ref = uid(platform, "plugin", "ref")
    plugin_build = uid(platform, "plugin", "build")
    provider_ref = uid(platform, "provider", "ref")
    runtime_ref = uid(platform, "runtime", "ref")
    embed_phase = uid(platform, "embed")
    tunnels_group = uid(platform, "tunnels-group")

    build_files = [
        f"\t\t{plugin_build} /* ThujiaVpnPlugin.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {plugin_ref} /* ThujiaVpnPlugin.swift */; }};",
    ]
    file_refs = [
        f'\t\t{plugin_ref} /* ThujiaVpnPlugin.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = ThujiaVpnPlugin.swift; path = ../apple/ThujiaVpnPlugin.swift; sourceTree = "<group>"; }};',
        f'\t\t{provider_ref} /* PacketTunnelProvider.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = PacketTunnelProvider.swift; path = ../apple/PacketTunnel/PacketTunnelProvider.swift; sourceTree = "<group>"; }};',
        f'\t\t{runtime_ref} /* CoreRuntime.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = CoreRuntime.swift; path = ../apple/PacketTunnel/CoreRuntime.swift; sourceTree = "<group>"; }};',
    ]

    extra = {
        "native": [],
        "proxy": [],
        "dep": [],
        "sources": [],
        "fw": [],
        "res": [],
        "cfg": [],
        "cfglist": [],
        "embed_files": [],
        "products": [],
        "plists": [],
        "target_lines": [],
        "runner_deps": [],
    }

    for core in CORES:
        name = tname(core)
        target_id = uid(platform, core, "target")
        product_id = uid(platform, core, "product")
        sources_id = uid(platform, core, "sources")
        fw_id = uid(platform, core, "fw")
        res_id = uid(platform, core, "res")
        cfg_list = uid(platform, core, "cfglist")
        plist_ref = uid(platform, core, "plist")
        proxy_id = uid(platform, core, "proxy")
        dep_id = uid(platform, core, "dep")
        embed_bf = uid(platform, core, "embed")
        prov_bf = uid(platform, core, "provbf")
        rt_bf = uid(platform, core, "rtbf")
        cfgs = {
            "Debug": uid(platform, core, "cfg", "debug"),
            "Release": uid(platform, core, "cfg", "release"),
            "Profile": uid(platform, core, "cfg", "profile"),
        }

        build_files.append(
            f"\t\t{prov_bf} /* PacketTunnelProvider.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {provider_ref} /* PacketTunnelProvider.swift */; }};"
        )
        build_files.append(
            f"\t\t{rt_bf} /* CoreRuntime.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {runtime_ref} /* CoreRuntime.swift */; }};"
        )
        build_files.append(
            f"\t\t{embed_bf} /* {name}.appex in Embed App Extensions */ = {{isa = PBXBuildFile; fileRef = {product_id} /* {name}.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};"
        )
        file_refs.append(
            f'\t\t{product_id} /* {name}.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = {name}.appex; sourceTree = BUILT_PRODUCTS_DIR; }};'
        )
        file_refs.append(
            f'\t\t{plist_ref} /* Info-{core}.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; name = "Info-{core}.plist"; path = "Tunnels/Info-{core}.plist"; sourceTree = "<group>"; }};'
        )
        extra["products"].append(f"\t\t\t\t{product_id} /* {name}.appex */,")
        extra["plists"].append(f"\t\t\t\t{plist_ref} /* Info-{core}.plist */,")
        extra["embed_files"].append(
            f"\t\t\t\t{embed_bf} /* {name}.appex in Embed App Extensions */,"
        )
        extra["target_lines"].append(f"\t\t\t\t{target_id} /* {name} */,")
        extra["runner_deps"].append(f"\t\t\t\t{dep_id} /* PBXTargetDependency */,")
        extra["sources"].append(
            f"""\t\t{sources_id} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{prov_bf} /* PacketTunnelProvider.swift in Sources */,
				{rt_bf} /* CoreRuntime.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};"""
        )
        extra["fw"].append(
            f"""\t\t{fw_id} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};"""
        )
        extra["res"].append(
            f"""\t\t{res_id} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};"""
        )
        extra["native"].append(
            f"""\t\t{target_id} /* {name} */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {cfg_list} /* Build configuration list for PBXNativeTarget "{name}" */;
			buildPhases = (
				{sources_id} /* Sources */,
				{fw_id} /* Frameworks */,
				{res_id} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = {name};
			productName = {name};
			productReference = {product_id} /* {name}.appex */;
			productType = "com.apple.product-type.app-extension";
		}};"""
        )
        extra["proxy"].append(
            f"""\t\t{proxy_id} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {project_id} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {target_id};
			remoteInfo = {name};
		}};"""
        )
        extra["dep"].append(
            f"""\t\t{dep_id} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {target_id} /* {name} */;
			targetProxy = {proxy_id} /* PBXContainerItemProxy */;
		}};"""
        )
        for cfg_name, cfg_id in cfgs.items():
            extra["cfg"].append(
                f"""\t\t{cfg_id} /* {cfg_name} */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				CODE_SIGN_ENTITLEMENTS = {entitlements};
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = "$(FLUTTER_BUILD_NUMBER)";
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "Tunnels/Info-{core}.plist";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@executable_path/../../Frameworks",
				);
				MARKETING_VERSION = "$(FLUTTER_BUILD_NAME)";
				PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_PREFIX}.{core};
				PRODUCT_NAME = {name};
				SKIP_INSTALL = YES;
				SWIFT_VERSION = 5.0;
{extra_build_settings}			}};
			name = {cfg_name};
		}};"""
            )
        extra["cfglist"].append(
            f"""\t\t{cfg_list} /* Build configuration list for PBXNativeTarget "{name}" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{cfgs['Debug']} /* Debug */,
				{cfgs['Release']} /* Release */,
				{cfgs['Profile']} /* Profile */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};"""
        )

    pbx = insert_before(pbx, "/* End PBXBuildFile section */", "\n".join(build_files) + "\n")
    pbx = insert_before(pbx, "/* End PBXFileReference section */", "\n".join(file_refs) + "\n")
    pbx = insert_before(
        pbx, "/* End PBXContainerItemProxy section */", "\n".join(extra["proxy"]) + "\n"
    )
    pbx = insert_before(
        pbx,
        "/* End PBXNativeTarget section */",
        "\n".join(extra["native"]) + f"\n\t\t/* {MARKER} */\n",
    )
    pbx = insert_before(
        pbx, "/* End PBXTargetDependency section */", "\n".join(extra["dep"]) + "\n"
    )
    pbx = insert_before(
        pbx, "/* End PBXSourcesBuildPhase section */", "\n".join(extra["sources"]) + "\n"
    )
    pbx = insert_before(
        pbx, "/* End PBXFrameworksBuildPhase section */", "\n".join(extra["fw"]) + "\n"
    )
    pbx = insert_before(
        pbx, "/* End PBXResourcesBuildPhase section */", "\n".join(extra["res"]) + "\n"
    )
    pbx = insert_before(
        pbx, "/* End XCBuildConfiguration section */", "\n".join(extra["cfg"]) + "\n"
    )
    pbx = insert_before(
        pbx, "/* End XCConfigurationList section */", "\n".join(extra["cfglist"]) + "\n"
    )

    embed_block = f"""\t\t{embed_phase} /* Embed App Extensions */ = {{
			isa = PBXCopyFilesBuildPhase;
			buildActionMask = 2147483647;
			dstPath = "";
			dstSubfolderSpec = 13;
			files = (
{chr(10).join(extra['embed_files'])}
			);
			name = "Embed App Extensions";
			runOnlyForDeploymentPostprocessing = 0;
		}};
"""
    pbx = insert_before(pbx, "/* End PBXCopyFilesBuildPhase section */", embed_block)

    if embed_after not in pbx:
        raise SystemExit(f"embed_after not found: {embed_after!r}")
    pbx = pbx.replace(
        embed_after,
        embed_after + f"\n\t\t\t\t{embed_phase} /* Embed App Extensions */,",
        1,
    )

    deps_empty = """			dependencies = (
			);
			name = Runner;"""
    deps_added = (
        "			dependencies = (\n"
        + "\n".join(extra["runner_deps"])
        + "\n			);\n			name = Runner;"
    )
    if deps_empty in pbx:
        pbx = pbx.replace(deps_empty, deps_added, 1)
    else:
        # macOS Runner already depends on Flutter Assemble.
        needle = "			name = Runner;\n			packageProductDependencies = ("
        if needle not in pbx:
            raise SystemExit("could not insert Runner target dependencies")
        pbx = pbx.replace(
            "			dependencies = (\n				33CC11202044C79F0003C045 /* PBXTargetDependency */,\n			);\n			name = Runner;",
            "			dependencies = (\n				33CC11202044C79F0003C045 /* PBXTargetDependency */,\n"
            + "\n".join(extra["runner_deps"])
            + "\n			);\n			name = Runner;",
            1,
        )

    pbx = pbx.replace(
        targets_after,
        targets_after + "\n" + "\n".join(extra["target_lines"]),
        1,
    )

    products_needle = f"{product_comment},"
    if products_needle not in pbx:
        raise SystemExit(f"products needle not found: {products_needle!r}")
    pbx = pbx.replace(
        products_needle,
        products_needle + "\n" + "\n".join(extra["products"]),
        1,
    )

    tunnels_group_block = f"""\t\t{tunnels_group} /* ThujiaTunnels */ = {{
			isa = PBXGroup;
			children = (
				{provider_ref} /* PacketTunnelProvider.swift */,
				{runtime_ref} /* CoreRuntime.swift */,
{chr(10).join(extra['plists'])}
			);
			name = ThujiaTunnels;
			sourceTree = "<group>";
		}};
"""
    pbx = insert_before(pbx, "/* End PBXGroup section */", tunnels_group_block)

    # Add plugin + tunnels group to root children
    root_child_line = f"{root_group} = {{"
    if f"{plugin_ref} /* ThujiaVpnPlugin.swift */" not in pbx.split(root_child_line)[-1][:800]:
        pbx = pbx.replace(
            f"{root_group} = {{\n			isa = PBXGroup;\n			children = (\n",
            f"{root_group} = {{\n			isa = PBXGroup;\n			children = (\n"
            f"				{plugin_ref} /* ThujiaVpnPlugin.swift */,\n"
            f"				{tunnels_group} /* ThujiaTunnels */,\n",
            1,
        )

    # Plugin into Runner sources
    pbx = pbx.replace(
        f"{runner_sources} /* Sources */ = {{\n			isa = PBXSourcesBuildPhase;\n			buildActionMask = 2147483647;\n			files = (\n",
        f"{runner_sources} /* Sources */ = {{\n			isa = PBXSourcesBuildPhase;\n			buildActionMask = 2147483647;\n			files = (\n"
        f"				{plugin_build} /* ThujiaVpnPlugin.swift in Sources */,\n",
        1,
    )

    pbx = pbx.replace(
        "PRODUCT_BUNDLE_IDENTIFIER = com.vpnmastery.vpnMastery;",
        "PRODUCT_BUNDLE_IDENTIFIER = com.vpnmastery.vpn_mastery;",
    )
    pbx = pbx.replace(
        "PRODUCT_BUNDLE_IDENTIFIER = com.vpnmastery.vpnMastery.RunnerTests;",
        "PRODUCT_BUNDLE_IDENTIFIER = com.vpnmastery.vpn_mastery.RunnerTests;",
    )

    pbx_path.write_text(pbx, encoding="utf-8")
    print(f"injected {platform} Packet Tunnel targets -> {pbx_path}")


def main() -> None:
    inject(
        ROOT / "app/ios/Runner.xcodeproj/project.pbxproj",
        platform="ios",
        plist_dir=ROOT / "app/ios/Tunnels",
        project_id="97C146E61CF9000F007C117D",
        runner_target="97C146ED1CF9000F007C117D",
        runner_sources="97C146EA1CF9000F007C117D",
        products_group="97C146EF1CF9000F007C117D",
        root_group="97C146E51CF9000F007C117D",
        embed_after="\t\t\t\t9705A1C41CF9048500538489 /* Embed Frameworks */,",
        targets_after="\t\t\t\t97C146ED1CF9000F007C117D /* Runner */,",
        entitlements="../apple/PacketTunnel/Tunnel.entitlements",
        extra_build_settings="\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 15.0;\n\t\t\t\tTARGETED_DEVICE_FAMILY = \"1,2\";\n",
        product_comment="97C146EE1CF9000F007C117D /* Runner.app */",
    )
    ios_pbx = ROOT / "app/ios/Runner.xcodeproj/project.pbxproj"
    text = ios_pbx.read_text(encoding="utf-8")
    text = text.replace("IPHONEOS_DEPLOYMENT_TARGET = 13.0;", "IPHONEOS_DEPLOYMENT_TARGET = 15.0;")
    text = re.sub(
        r"(INFOPLIST_FILE = Runner/Info.plist;\n)",
        r"\1				CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;\n",
        text,
    )
    ios_pbx.write_text(text, encoding="utf-8")

    inject(
        ROOT / "app/macos/Runner.xcodeproj/project.pbxproj",
        platform="macos",
        plist_dir=ROOT / "app/macos/Tunnels",
        project_id="33CC10E52044A3C60003C045",
        runner_target="33CC10EC2044A3C60003C045",
        runner_sources="33CC10E92044A3C60003C045",
        products_group="33CC10EE2044A3C60003C045",
        root_group="33CC10E42044A3C60003C045",
        embed_after="\t\t\t\t33CC110E2044A8840003C045 /* Bundle Framework */,",
        targets_after="\t\t\t\t33CC10EC2044A3C60003C045 /* Runner */,",
        entitlements="../apple/PacketTunnel/Tunnel-macOS.entitlements",
        extra_build_settings="\t\t\t\tMACOSX_DEPLOYMENT_TARGET = 13.0;\n\t\t\t\tCOMBINE_HIDPI_IMAGES = YES;\n",
        product_comment="33CC10ED2044A3C60003C045 /* vpn_mastery.app */",
    )


if __name__ == "__main__":
    main()
