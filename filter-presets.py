import json
import os
import subprocess
import platform
import shutil
import sys

def find_llvm_bin():
    """Find the LLVM bin directory on Windows, preferring MSYS2 ucrt64 then standalone LLVM.

    MSYS2 ucrt64 is preferred because the Windows Ninja preset uses GNU-style linking
    (wxWidgets emits --out-implib flags), which requires windres rather than llvm-rc.
    """
    # MSYS2 ucrt64 bundles windres and routes clang++ through GNU ld.
    msys2_candidates = [
        "C:/msys64/ucrt64/bin",
    ]
    for path in msys2_candidates:
        if os.path.isfile(os.path.join(path, "clang++.exe")):
            return path.replace("\\", "/")
    # Standalone LLVM installs.
    candidates = [
        "C:/LLVM/bin",
        "C:/Program Files/LLVM/bin",
    ]
    for path in candidates:
        if os.path.isfile(os.path.join(path, "clang++.exe")):
            return path.replace("\\", "/")
    exe = shutil.which("clang++")
    if exe:
        return os.path.dirname(exe).replace("\\", "/")
    return None


def find_windres():
    """Find windres on Windows, checking MSYS2 environments."""
    candidates = [
        "C:/msys64/ucrt64/bin/windres.exe",
        "C:/msys64/mingw64/bin/windres.exe",
        "C:/msys64/clang64/bin/windres.exe",
    ]
    for path in candidates:
        if os.path.isfile(path):
            return path.replace("\\", "/")
    exe = shutil.which("windres")
    if exe:
        return exe.replace("\\", "/")
    return None


def patch_windows_compiler_paths(data, llvm_bin):
    """Rewrite the Windows hidden preset's compiler cacheVariables to the detected LLVM bin."""
    for preset in data.get("configurePresets", []):
        if preset.get("name") == "Windows" and preset.get("hidden"):
            cv = preset.setdefault("cacheVariables", {})
            cv["CMAKE_CXX_COMPILER"]                 = f"{llvm_bin}/clang++.exe"
            cv["CMAKE_CXX_COMPILER_CLANG_SCAN_DEPS"] = f"{llvm_bin}/clang-scan-deps.exe"
            cv["CMAKE_C_COMPILER"]                   = f"{llvm_bin}/clang.exe"
            # GNU-style linking requires windres (produces COFF objects) rather than
            # llvm-rc (produces PE .res files that only lld-link/MSVC can consume).
            # Prefer windres co-located with clang++ (MSYS2 ucrt64), then search
            # MSYS2 environments when using a standalone LLVM install.
            windres_path = os.path.join(llvm_bin.replace("/", os.sep), "windres.exe")
            if os.path.isfile(windres_path):
                # MSYS2 ucrt64 clang++ — windres and GNU ld are co-located.
                cv["CMAKE_RC_COMPILER"] = f"{llvm_bin}/windres.exe"
                cv.pop("CMAKE_LINKER", None)
            else:
                external_windres = find_windres()
                if external_windres:
                    # Standalone LLVM clang++ + MSYS2 windres: use ld.lld with windres.
                    cv["CMAKE_RC_COMPILER"] = external_windres
                    cv["CMAKE_LINKER"]      = f"{llvm_bin}/ld.lld.exe"
                else:
                    # No windres available — fall back to lld-link + llvm-rc.
                    cv["CMAKE_LINKER"]      = f"{llvm_bin}/lld-link.exe"
                    cv["CMAKE_RC_COMPILER"] = f"{llvm_bin}/llvm-rc.exe"
            break


def find_openssl_root():
    """Find OpenSSL root on Windows, preferring MSYS2 ucrt64 then the Win64 installer."""
    candidates = [
        "C:/msys64/ucrt64",
        "C:/Program Files/OpenSSL-Win64",
    ]
    for root in candidates:
        if os.path.isfile(os.path.join(root, "include", "openssl", "ssl.h")):
            return root.replace("\\", "/")
    return None


def _openssl_lib_paths(root, link_type, build_type):
    """Return (ssl_lib, crypto_lib) import-library paths for the given root and preset type."""
    if root == "C:/msys64/ucrt64":
        suffix = ".dll.a" if link_type == "Shared" else ".a"
        return (f"{root}/lib/libssl{suffix}", f"{root}/lib/libcrypto{suffix}")
    # Win32 OpenSSL installer layout uses MDd/MD sub-directories
    vc_suffix = "MDd" if build_type == "Debug" else "MD"
    return (
        f"{root}/lib/VC/x64/{vc_suffix}/libssl.lib",
        f"{root}/lib/VC/x64/{vc_suffix}/libcrypto.lib",
    )


def patch_windows_openssl_paths(data, openssl_root):
    """Set OPENSSL_ROOT_DIR in the hidden Windows preset and SSL_EAY/LIB_EAY in concrete presets."""
    for preset in data.get("configurePresets", []):
        if preset.get("name") == "Windows" and preset.get("hidden"):
            preset.setdefault("cacheVariables", {})["OPENSSL_ROOT_DIR"] = openssl_root
            break

    for preset in data.get("configurePresets", []):
        if preset.get("hidden"):
            continue
        inherits = preset.get("inherits", [])
        if "Windows" not in inherits:
            continue
        link_type = "Shared" if "Shared" in inherits else "Static"
        build_type = "Debug" if "Debug" in inherits else "Release"
        ssl_lib, crypto_lib = _openssl_lib_paths(openssl_root, link_type, build_type)
        cv = preset.setdefault("cacheVariables", {})
        cv["SSL_EAY"] = ssl_lib
        cv["LIB_EAY"] = crypto_lib


def read_json(file_path):
    """Reads a JSON file and returns the data."""
    with open(file_path, 'r', encoding='utf-8') as file:
        data = json.load(file)
        return data

def is_cross_compile_preset(preset):
    """
    Returns False - cross-compiling is no longer supported
    """
    return False


def process_presets(presets):
    """
    Process presets to separate hidden, conditional, and inherited conditions.
    """
    hidden_presets = []
    conditional_presets = {}
    processed_presets = []

    for preset in presets:
        if preset.get("hidden"):
            hidden_presets.append(preset)
            if "condition" in preset:
                # Cross-compile hidden base presets: always register their
                # condition so inheriting presets resolve correctly, but also
                # mark them as cross-compile so we skip condition filtering.
                conditional_presets[preset["name"]] = preset["condition"]
        else:
            if is_cross_compile_preset(preset):
                # Cross-compile visible presets: include unconditionally,
                # strip any inherited conditions so they survive filtering.
                preset.pop("condition", None)
                processed_presets.append(preset)
            else:
                inherited_conditions = [
                    conditional_presets[inherited]
                    for inherited in preset.get("inherits", [])
                    if inherited in conditional_presets
                    and not is_cross_compile_preset({"name": inherited})
                ]
                if inherited_conditions:
                    preset["condition"] = (
                        {"type": "allOf", "conditions": inherited_conditions}
                        if len(inherited_conditions) > 1
                        else inherited_conditions[0]
                    )
                processed_presets.append(preset)

    return hidden_presets, processed_presets, conditional_presets

def evaluate_expression(expression):
    """
    Evaluate an expression (e.g., variables like ${hostSystemName}).
    # Check for ${hostSystemName}, which requires executing `uname`
    """
    if expression == "${hostSystemName}":
        this_platform = platform.system()  # Returns "Windows", "Linux", "Darwin", etc.
        # MSYS2/Git-Bash/Cygwin Python builds report their POSIX layer's uname
        # (e.g. "MINGW64_NT-10.0-26200", "MSYS_NT-...", "CYGWIN_NT-...") rather
        # than "Windows", even though the underlying OS is Windows. Normalize
        # so "${hostSystemName}" == "Windows" conditions still match.
        if this_platform.startswith(("MINGW", "MSYS", "CYGWIN")):
            return "Windows"
        return this_platform

    # Check for environment variable patterns like $env{VAR_NAME}
    elif expression.startswith("$env{") and expression.endswith("}"):
        env_var = expression[5:-1]  # Extract the environment variable name
        return os.getenv(env_var, "")  # Return its value or an empty string if not found

    # Default: return the expression as is
    return expression

def evaluate_condition(condition):
    """
    Evaluate a condition object.
    :param condition: Condition object with 'type', 'lhs', 'rhs', etc.
    :return: True if the condition is met, False otherwise.
    """
    condition_type = condition.get("type")

    # Handle 'equals' condition
    if condition_type == "equals":
        lhs = evaluate_expression(condition["lhs"])
        rhs = evaluate_expression(condition["rhs"])
        return lhs == rhs

    # Handle 'anyOf' condition
    elif condition_type == "anyOf":
        return any(evaluate_condition(cond) for cond in condition["conditions"])

    # Handle 'allOf' condition
    elif condition_type == "allOf":
        return all(evaluate_condition(cond) for cond in condition["conditions"])

    # Unknown condition type
    return False


def filter_presets_by_conditions(presets):
    """Filters presets based on their conditions."""
    filtered_presets = []

    for preset in presets:
        condition = preset.get("condition")
        if condition is None or evaluate_condition(condition):
            filtered_presets.append(preset)

    return filtered_presets


def save_json(file_path, data):
    """Writes the data to a JSON file."""
    with open(file_path, "w", encoding="utf-8") as file:
        json.dump(data, file, indent=2)


def main(in_file, out_file):
    """Process the presets from the input file and save to the output file."""
    data = read_json(in_file)

    if evaluate_expression("${hostSystemName}") == "Windows":
        llvm_bin = find_llvm_bin()
        if llvm_bin:
            patch_windows_compiler_paths(data, llvm_bin)
        openssl_root = find_openssl_root()
        if openssl_root:
            patch_windows_openssl_paths(data, openssl_root)

    # Process configurePresets
    presets = data.get("configurePresets", [])  # Access the correct section

    # Combine steps 1 and 2 into a single step
    hidden_presets, presets, conditional_presets = process_presets(presets)

    # Step 3: Filter presets based on their conditions
    unfiltered_count = len(presets)
    presets = filter_presets_by_conditions(presets)

    # Sanity check: if we resolved to a known host platform but ended up with
    # zero presets whose name mentions that platform, conditions are almost
    # certainly evaluating against the wrong hostSystemName (e.g. a Python
    # build reporting "MINGW64_NT-..." instead of "Windows") and everything
    # got silently filtered out. Warn loudly instead of writing an empty set.
    host = evaluate_expression("${hostSystemName}")
    if unfiltered_count > 0 and host in ("Windows", "Linux", "Darwin"):
        host_matches = [p for p in presets if host in p.get("name", "")]
        if not host_matches:
            print(
                f"WARNING: detected host platform '{host}' but no configure "
                f"presets for it survived condition filtering (started with "
                f"{unfiltered_count} candidate presets, kept {len(presets)} "
                f"total). This usually means platform.system() is reporting "
                f"an unexpected value — check with: "
                f"python3 -c \"import platform; print(platform.system())\"",
                file=sys.stderr,
            )

    # Step 3.5: Rename visible configure presets to readable names that retain
    # the platform prefix, replacing "Platform (Variant)" with "Platform Variant".
    # Examples:
    #   "Linux (Debug Shared)"          -> "Linux Debug Shared"
    #   "macOS (Staged Release Shared)" -> "macOS Staged Release Shared"
    #   "Windows (VS Debug Shared)"     -> "Windows VS Debug Shared"
    # We also keep a name mapping to update buildPresets accordingly.
    import re
    name_map = {}
    # Match "Prefix (Variant)" — capture prefix and variant separately
    concise_pattern = re.compile(r"^(.+?)\s*\(\s*(.+)\s*\)$")
    for preset in presets:
        orig_name = preset.get("name", "")
        m = concise_pattern.match(orig_name)
        if m:
            prefix = m.group(1).strip()
            variant = m.group(2).strip()
            new_name = f"{prefix} {variant}"
            if new_name != orig_name:
                name_map[orig_name] = new_name
                preset["name"] = new_name
                preset["displayName"] = new_name
        else:
            new_name = orig_name
        # Stamp MCA_PRESET so CMakeLists.txt can read back the active preset name
        # without parsing .modules, enabling multi-platform superbuild invocations.
        if "cacheVariables" not in preset:
            preset["cacheVariables"] = {}
        preset["cacheVariables"]["MCA_PRESET"] = new_name

    # Step 3.6: Drop the leading platform word ("Linux Debug" -> "Debug"). Only one
    # platform's presets survive the condition filter, so the prefix is redundant.
    # A hidden base preset with the same short name (e.g. "Debug") would collide,
    # so such hidden presets are renamed "<name> Base" and every "inherits" updated.
    platform_prefix = re.compile(r"^(?:Linux|Darwin|macOS|Windows)\s+(.+)$")
    short_map = {}
    for preset in presets:
        m = platform_prefix.match(preset.get("name", ""))
        if m:
            short_map[preset["name"]] = m.group(1).strip()

    if short_map:
        short_names = set(short_map.values())
        hidden_map = {}
        for h in hidden_presets:
            if h.get("name") in short_names:
                hidden_map[h["name"]] = f"{h['name']} Base"
                h["name"] = hidden_map[h["name"]]
        if hidden_map:
            for preset in hidden_presets + presets:
                if "inherits" in preset:
                    inh = preset["inherits"]
                    if isinstance(inh, str):
                        inh = [inh]
                    preset["inherits"] = [hidden_map.get(i, i) for i in inh]

        for preset in presets:
            old = preset["name"]
            if old in short_map:
                new = short_map[old]
                preset["name"] = new
                preset["displayName"] = new
                preset.setdefault("cacheVariables", {})["MCA_PRESET"] = new
                # Re-point any earlier mapping (orig -> old) and the old name itself.
                for k, v in list(name_map.items()):
                    if v == old:
                        name_map[k] = new
                name_map[old] = new

    # Step 4: Add the hidden presets back to the final list
    final_presets = hidden_presets + presets

    # Step 5: Save the new JSON to the output file
    data["configurePresets"] = final_presets  # Update the presets section

    # Process buildPresets if they exist
    if "buildPresets" in data:
        build_presets = data.get("buildPresets", [])

        # Update build presets' configurePreset names according to the rename map
        for bp in build_presets:
            cfg = bp.get("configurePreset")
            if cfg in name_map:
                bp["configurePreset"] = name_map[cfg]

        # Ensure build preset names align with their configurePreset names.
        concise_pattern = re.compile(r"^(.+?)\s*\(\s*(.+)\s*\)$")
        for bp in build_presets:
            bp_name = bp.get("name", "")
            if bp_name in name_map:
                new_name = name_map[bp_name]
            else:
                m = concise_pattern.match(bp_name)
                if m:
                    new_name = f"{m.group(1).strip()} {m.group(2).strip()}"
                else:
                    new_name = bp.get("configurePreset", bp_name)
            bp["name"] = new_name
            bp["displayName"] = new_name

        # Get the names of the filtered (and possibly renamed) configurePresets (non-hidden)
        valid_configure_preset_names = [preset["name"] for preset in presets]

        # Filter buildPresets to only include those whose configurePreset is in the valid list
        filtered_build_presets = [
            bp for bp in build_presets
            if bp.get("configurePreset") in valid_configure_preset_names
        ]

        data["buildPresets"] = filtered_build_presets

    save_json(out_file, data)


if len(sys.argv) != 3 or sys.argv[1] is None or sys.argv[1] == '' or sys.argv[2] is None or sys.argv[2] == '' :
    print("Usage: Preset-Template Output-Name")
    sys.exit(1)

if len(sys.argv) >= 2 and not sys.argv[1] is None and not sys.argv[1] == '':
    input_file = sys.argv[1]
else:
    input_file = "CMakeFiles/templates/CMakePresets.in"

if len(sys.argv) >= 3 and not sys.argv[2] is None and not sys.argv[2] == '':
    output_file = sys.argv[2]
else:
    output_file = "CMakePresets.json"

main(input_file, output_file)