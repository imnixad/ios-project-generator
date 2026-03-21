#!/usr/bin/env bash
# Interactive scaffold: SwiftUI iOS app + local SPM (Core, DesignSystem, Features) + xcworkspace.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
TEMPLATE_DIR="$SCRIPT_DIR/templates"

# --- terminal style ----------------------------------------------------------
readonly C_RESET=$'\033[0m'
readonly C_DIM=$'\033[2m'
readonly C_BOLD=$'\033[1m'
readonly C_CYAN=$'\033[36m'
readonly C_GREEN=$'\033[32m'
readonly C_YELLOW=$'\033[33m'
readonly C_RED=$'\033[31m'
readonly C_MAGENTA=$'\033[35m'

print_header() {
  local title="$1"
  echo ""
  echo "${C_CYAN}${C_BOLD}╔════════════════════════════════════════════════════════════════╗${C_RESET}"
  printf "${C_CYAN}${C_BOLD}║${C_RESET} %-62s ${C_CYAN}${C_BOLD}║${C_RESET}\n" "$title"
  echo "${C_CYAN}${C_BOLD}╚════════════════════════════════════════════════════════════════╝${C_RESET}"
  echo ""
}

print_step() {
  echo "${C_MAGENTA}▸${C_RESET} ${C_BOLD}$1${C_RESET}"
}

print_ok() {
  echo "${C_GREEN}✓${C_RESET} $1"
}

print_warn() {
  echo "${C_YELLOW}⚠${C_RESET} $1"
}

print_err() {
  echo "${C_RED}✗${C_RESET} $1" >&2
}

# --- helpers -----------------------------------------------------------------
trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

pbx_uuid() {
  openssl rand -hex 12 | tr '[:lower:]' '[:upper:]'
}

# PascalCase identifier for Swift / Xcode target (no spaces).
to_pascal_case() {
  local s="$1"
  s=$(echo "$s" | sed -E 's/[^a-zA-Z0-9]+/ /g' | tr -s ' ' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  [[ -z "$s" ]] && { echo ""; return; }
  # Multiple words: Title-case each segment (my cool app -> MyCoolApp).
  if [[ "$s" == *" "* ]]; then
    local result="" w first rest
    for w in $s; do
      [[ -z "$w" ]] && continue
      first=$(echo "${w:0:1}" | tr '[:lower:]' '[:upper:]')
      rest=$(echo "${w:1}" | tr '[:upper:]' '[:lower:]')
      result+="${first}${rest}"
    done
    echo "$result"
    return
  fi
  # Single token: preserve interior capitals (DemoApp stays DemoApp); only first char upper.
  local f="${s:0:1}" r="${s:1}"
  f=$(echo "$f" | tr '[:lower:]' '[:upper:]')
  echo "$f$r"
}

# SPM Package.swift: iOS major → .v13…v18; swift-tools-version must expose that IOSVersion in PackageDescription.
spm_ios_enum_major() {
  local raw="${1%%.*}"
  raw=$((10#$raw)) || raw=16
  if (( raw < 13 )); then print_warn "iOS major $raw raised to 13 for Package.swift"; raw=13; fi
  if (( raw > 18 )); then print_warn "iOS major $raw clamped to 18 for Package.swift"; raw=18; fi
  echo "$raw"
}

# Minimum swift-tools-version for .iOS(.vN) (aligned with SwiftPM / PackageDescription releases).
spm_swift_tools_for_ios_major() {
  local m="$1"
  if (( m >= 18 )); then echo "6.0"   # .v18 → PackageDescription 6.0
  elif (( m >= 17 )); then echo "5.9" # .v17
  elif (( m >= 16 )); then echo "5.7" # .v16
  else echo "5.5"                     # .v13…v15
  fi
}

lowercase_bundle_token() {
  echo "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+//g'
}

require_xcode() {
  if ! xcode-select -p &>/dev/null; then
    print_err "Xcode command line tools not found. Install Xcode and run: xcode-select --switch ..."
    exit 1
  fi
  if ! command -v xcodebuild &>/dev/null; then
    print_err "xcodebuild not in PATH."
    exit 1
  fi
}

require_python3() {
  if ! command -v python3 &>/dev/null; then
    print_err "python3 not found. Template substitution requires Python 3."
    exit 1
  fi
}

# Replaces __PROJECT_NAME__, __STRUCT_NAME__, __AUTHOR__, __DATE__ (safe for any author string).
substitute_template() {
  local src="$1" dest="$2"
  export PROJECT_NAME STRUCT_NAME AUTHOR_NAME HEADER_DATE
  python3 -c '
import pathlib, os, sys
src, dest = sys.argv[1], sys.argv[2]
t = pathlib.Path(src).read_text(encoding="utf-8")
for old, key in [
    ("__PROJECT_NAME__", "PROJECT_NAME"),
    ("__STRUCT_NAME__", "STRUCT_NAME"),
    ("__AUTHOR__", "AUTHOR_NAME"),
    ("__DATE__", "HEADER_DATE"),
]:
    t = t.replace(old, os.environ[key])
pathlib.Path(dest).write_text(t, encoding="utf-8")
' "$src" "$dest"
}

# Body from caller stdin; header uses PROJECT_NAME, AUTHOR_NAME, HEADER_DATE (any characters safe).
write_swift_with_header() {
  local dest="$1" swift_basename="$2"
  export W_DEST="$dest" W_SWIFT="$swift_basename" PROJECT_NAME AUTHOR_NAME HEADER_DATE
  python3 -c '
import pathlib, os, sys
dest = os.environ["W_DEST"]
swift = os.environ["W_SWIFT"]
project = os.environ["PROJECT_NAME"]
author = os.environ["AUTHOR_NAME"]
date = os.environ["HEADER_DATE"]
body = sys.stdin.read()
header = (
    "//\n"
    f"//  {swift}\n"
    f"//  {project}\n"
    "//\n"
    f"//  Created by {author} on {date}.\n"
    "//\n"
    "\n"
)
pathlib.Path(dest).write_text(header + body, encoding="utf-8")
'
}

# --- prompts -----------------------------------------------------------------
print_header "Interactive iOS modular project generator"

require_xcode
require_python3

echo "${C_DIM}Templates: $TEMPLATE_DIR${C_RESET}"
echo ""

read -r -p "$(echo ${C_CYAN}Project name${C_RESET}) (PascalCase recommended, e.g. MyApp): " RAW_NAME
RAW_NAME="$(trim "$RAW_NAME")"
PROJECT_NAME="$(to_pascal_case "$RAW_NAME")"
if [[ -z "$PROJECT_NAME" ]]; then
  print_err "Invalid project name."
  exit 1
fi
if ! [[ "$PROJECT_NAME" =~ ^[A-Za-z][A-Za-z0-9]*$ ]]; then
  print_err "After normalization, name must be alphanumeric and start with a letter (got: $PROJECT_NAME)"
  exit 1
fi
STRUCT_NAME="${PROJECT_NAME}App"

AUTHOR_SUGGEST="$(git config user.name 2>/dev/null || true)"
AUTHOR_SUGGEST="$(trim "$AUTHOR_SUGGEST")"
if [[ -z "$AUTHOR_SUGGEST" ]]; then
  AUTHOR_SUGGEST="$(id -F 2>/dev/null || true)"
  AUTHOR_SUGGEST="$(trim "$AUTHOR_SUGGEST")"
fi
if [[ -n "$AUTHOR_SUGGEST" ]]; then
  read -r -p "$(echo ${C_CYAN}Author name${C_RESET}) (file headers) [$AUTHOR_SUGGEST]: " AUTHOR_NAME
else
  read -r -p "$(echo ${C_CYAN}Author name${C_RESET}) (file headers): " AUTHOR_NAME
fi
AUTHOR_NAME="$(trim "${AUTHOR_NAME:-$AUTHOR_SUGGEST}")"
if [[ -z "$AUTHOR_NAME" ]]; then
  print_err "Author name is required (used in source file headers)."
  exit 1
fi
HEADER_DATE="$(date "+%d.%m.%y")"

read -r -p "$(echo ${C_CYAN}iOS deployment target${C_RESET}) (e.g. 17.0) [17.0]: " DEPLOYMENT_TARGET
DEPLOYMENT_TARGET="$(trim "${DEPLOYMENT_TARGET:-17.0}")"
if ! [[ "$DEPLOYMENT_TARGET" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
  print_err "Invalid version: $DEPLOYMENT_TARGET"
  exit 1
fi

read -r -p "$(echo ${C_CYAN}Destination directory${C_RESET}) (folder will be created or must be empty): " DEST_RAW
DEST_RAW="${DEST_RAW/#\~/$HOME}"
DEST_RAW="$(trim "$DEST_RAW")"
if [[ -z "${DEST_RAW// }" ]]; then
  print_err "Destination is required."
  exit 1
fi
if [[ "$DEST_RAW" != /* ]]; then
  DEST_ROOT="$(pwd)/$DEST_RAW"
else
  DEST_ROOT="$DEST_RAW"
fi

read -r -p "$(echo ${C_CYAN}Bundle identifier${C_RESET}) [com.example.$(lowercase_bundle_token "$PROJECT_NAME")]: " BUNDLE_ID
BUNDLE_ID="$(trim "${BUNDLE_ID:-}")"
if [[ -z "$BUNDLE_ID" ]]; then
  BUNDLE_ID="com.example.$(lowercase_bundle_token "$PROJECT_NAME")"
fi

read -r -p "$(echo ${C_CYAN}Marketing version${C_RESET}) [1.0]: " MARKETING_VERSION
MARKETING_VERSION="$(trim "${MARKETING_VERSION:-1.0}")"

read -r -p "$(echo ${C_CYAN}Feature modules${C_RESET}) (comma-separated PascalCase names, or empty): " FEATURES_RAW

echo ""
print_step "Validating destination…"
if [[ -e "$DEST_ROOT" ]]; then
  if [[ -d "$DEST_ROOT" ]] && [[ -z "$(ls -A "$DEST_ROOT" 2>/dev/null)" ]]; then
    print_ok "Using empty existing directory."
  else
    print_err "Destination exists and is not empty: $DEST_ROOT"
    exit 1
  fi
else
  mkdir -p "$DEST_ROOT"
  print_ok "Created $DEST_ROOT"
fi

XCODEPROJ="$DEST_ROOT/${PROJECT_NAME}.xcodeproj"
if [[ -e "$XCODEPROJ" ]]; then
  print_err "Refusing to overwrite: $XCODEPROJ"
  exit 1
fi

# Parse features (always define array for set -u)
FEATURES=()
if [[ -n "${FEATURES_RAW// }" ]]; then
  IFS=',' read -ra _parts <<< "$FEATURES_RAW"
  for p in "${_parts[@]}"; do
    p="$(trim "$p")"
    [[ -z "$p" ]] && continue
    fn="$(to_pascal_case "$p")"
    if [[ -z "$fn" ]] || ! [[ "$fn" =~ ^[A-Za-z][A-Za-z0-9]*$ ]]; then
      print_err "Invalid feature name: $p"
      exit 1
    fi
    FEATURES+=("$fn")
  done
fi

SPM_MAJOR="$(spm_ios_enum_major "${DEPLOYMENT_TARGET%%.*}")"
SPM_SWIFT_TOOLS="$(spm_swift_tools_for_ios_major "$SPM_MAJOR")"

# --- filesystem scaffold -----------------------------------------------------
print_step "Creating folders and sources…"

mkdir -p "$DEST_ROOT/${PROJECT_NAME}/Preview Content"
mkdir -p "$DEST_ROOT/Packages/Common/Core/Sources/Core/MVI"
mkdir -p "$DEST_ROOT/Packages/Common/Core/Sources/Core/Networking"
mkdir -p "$DEST_ROOT/Packages/Common/Core/Sources/Core/Services"
mkdir -p "$DEST_ROOT/Packages/Common/DesignSystem/Sources/DesignSystem"

substitute_template "$TEMPLATE_DIR/App.swift.template" "$DEST_ROOT/${PROJECT_NAME}/${PROJECT_NAME}App.swift"
substitute_template "$TEMPLATE_DIR/ContentView.swift.template" "$DEST_ROOT/${PROJECT_NAME}/ContentView.swift"
cp -R "$TEMPLATE_DIR/Assets.xcassets/." "$DEST_ROOT/${PROJECT_NAME}/Assets.xcassets/"
cp -R "$TEMPLATE_DIR/Preview Content/." "$DEST_ROOT/${PROJECT_NAME}/Preview Content/"

for ((fi = 0; fi < ${#FEATURES[@]}; fi++)); do
  f="${FEATURES[fi]}"
  mkdir -p "$DEST_ROOT/Packages/Features/${f}/Sources/${f}"
done

# Package.swift — Core
cat > "$DEST_ROOT/Packages/Common/Core/Package.swift" <<EOF
// swift-tools-version: ${SPM_SWIFT_TOOLS}
import PackageDescription

let package = Package(
    name: "Core",
    platforms: [.iOS(.v${SPM_MAJOR})],
    products: [
        .library(name: "Core", targets: ["Core"]),
    ],
    targets: [
        .target(
            name: "Core",
            path: "Sources/Core"
        ),
    ]
)
EOF

substitute_template "$TEMPLATE_DIR/Core/MVI/Store.swift.template" "$DEST_ROOT/Packages/Common/Core/Sources/Core/MVI/Store.swift"

substitute_template "$TEMPLATE_DIR/Core/Networking/NetworkError.swift.template" "$DEST_ROOT/Packages/Common/Core/Sources/Core/Networking/NetworkError.swift"
substitute_template "$TEMPLATE_DIR/Core/Networking/Endpoint.swift.template" "$DEST_ROOT/Packages/Common/Core/Sources/Core/Networking/Endpoint.swift"
substitute_template "$TEMPLATE_DIR/Core/Networking/RequestBuilder.swift.template" "$DEST_ROOT/Packages/Common/Core/Sources/Core/Networking/RequestBuilder.swift"
substitute_template "$TEMPLATE_DIR/Core/Networking/HTTPClientProtocol.swift.template" "$DEST_ROOT/Packages/Common/Core/Sources/Core/Networking/HTTPClientProtocol.swift"
substitute_template "$TEMPLATE_DIR/Core/Networking/HTTPClient.swift.template" "$DEST_ROOT/Packages/Common/Core/Sources/Core/Networking/HTTPClient.swift"

substitute_template "$TEMPLATE_DIR/Core/Services/KeychainService.swift.template" "$DEST_ROOT/Packages/Common/Core/Sources/Core/Services/KeychainService.swift"
substitute_template "$TEMPLATE_DIR/Core/Services/UserDefaultsService.swift.template" "$DEST_ROOT/Packages/Common/Core/Sources/Core/Services/UserDefaultsService.swift"

# DesignSystem
cat > "$DEST_ROOT/Packages/Common/DesignSystem/Package.swift" <<EOF
// swift-tools-version: ${SPM_SWIFT_TOOLS}
import PackageDescription

let package = Package(
    name: "DesignSystem",
    platforms: [.iOS(.v${SPM_MAJOR})],
    products: [
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
    ],
    dependencies: [
        .package(path: "../Core"),
    ],
    targets: [
        .target(
            name: "DesignSystem",
            dependencies: ["Core"],
            path: "Sources/DesignSystem"
        ),
    ]
)
EOF

write_swift_with_header "$DEST_ROOT/Packages/Common/DesignSystem/Sources/DesignSystem/DesignSystem.swift" "DesignSystem.swift" <<'EOF'
import SwiftUI
import Core

public enum DesignSystem {
    public static let placeholder = true
}
EOF

# Features
for ((fi = 0; fi < ${#FEATURES[@]}; fi++)); do
  f="${FEATURES[fi]}"
  cat > "$DEST_ROOT/Packages/Features/${f}/Package.swift" <<EOF
// swift-tools-version: ${SPM_SWIFT_TOOLS}
import PackageDescription

let package = Package(
    name: "${f}",
    platforms: [.iOS(.v${SPM_MAJOR})],
    products: [
        .library(name: "${f}", targets: ["${f}"]),
    ],
    dependencies: [
        .package(path: "../../Common/Core"),
        .package(path: "../../Common/DesignSystem"),
    ],
    targets: [
        .target(
            name: "${f}",
            dependencies: ["Core", "DesignSystem"],
            path: "Sources/${f}"
        ),
    ]
)
EOF
  write_swift_with_header "$DEST_ROOT/Packages/Features/${f}/Sources/${f}/${f}.swift" "${f}.swift" <<EOF
import SwiftUI
import Core
import DesignSystem

public struct ${f}RootView: View {
    public init() {}
    public var body: some View {
        Text("${f}")
            .font(.headline)
    }
}
EOF
done

print_ok "Sources and local packages created."

# --- pbxproj UUIDs -----------------------------------------------------------
G_MAIN=$(pbx_uuid)
G_PRODUCTS=$(pbx_uuid)
G_FW=$(pbx_uuid)
G_SRC=$(pbx_uuid)
G_PREVIEW=$(pbx_uuid)
FR_APP=$(pbx_uuid)
FR_CV=$(pbx_uuid)
FR_ASSETS=$(pbx_uuid)
FR_PREVIEW=$(pbx_uuid)
FR_PRODUCT=$(pbx_uuid)
BF_APP=$(pbx_uuid)
BF_CV=$(pbx_uuid)
BF_ASSETS=$(pbx_uuid)
BF_PREVIEW=$(pbx_uuid)
PH_SRC=$(pbx_uuid)
PH_RES=$(pbx_uuid)
PH_FW=$(pbx_uuid)
NTARGET=$(pbx_uuid)
PROJ=$(pbx_uuid)
BC_PD=$(pbx_uuid)
BC_PR=$(pbx_uuid)
BC_TD=$(pbx_uuid)
BC_TR=$(pbx_uuid)
CL_P=$(pbx_uuid)
CL_T=$(pbx_uuid)

PACK_ENTRIES=(
  "Packages/Common/Core|Core"
  "Packages/Common/DesignSystem|DesignSystem"
)
for ((fi = 0; fi < ${#FEATURES[@]}; fi++)); do
  f="${FEATURES[fi]}"
  PACK_ENTRIES+=("Packages/Features/${f}|${f}")
done

REF_LINES=""
DEP_LINES=""
FW_FILE_LINES=""
PBX_PKG_REF_BLOCK=""
PBX_PKG_DEP_BLOCK=""
PBX_PKG_BF_BLOCK=""

for entry in "${PACK_ENTRIES[@]}"; do
  IFS='|' read -r PPATH PPROD <<< "$entry"
  RREF=$(pbx_uuid)
  DDEP=$(pbx_uuid)
  BBF=$(pbx_uuid)
  REF_LINES+=$'\t\t\t\t'"$RREF /* XCLocalSwiftPackageReference \"$PPATH\" */,"$'\n'
  DEP_LINES+=$'\t\t\t\t'"$DDEP /* $PPROD */,"$'\n'
  FW_FILE_LINES+=$'\t\t\t\t'"$BBF /* $PPROD in Frameworks */,"$'\n'
  PBX_PKG_BF_BLOCK+=$'\t\t'"$BBF /* $PPROD in Frameworks */ = {isa = PBXBuildFile; productRef = $DDEP /* $PPROD */; };"$'\n'
  PBX_PKG_REF_BLOCK+=$'\t\t'"$RREF /* XCLocalSwiftPackageReference \"$PPATH\" */ = {"$'\n'
  PBX_PKG_REF_BLOCK+=$'\t\t\t'"isa = XCLocalSwiftPackageReference;"$'\n'
  PBX_PKG_REF_BLOCK+=$'\t\t\t'"relativePath = $PPATH;"$'\n'
  PBX_PKG_REF_BLOCK+=$'\t\t'"};"$'\n'
  PBX_PKG_DEP_BLOCK+=$'\t\t'"$DDEP /* $PPROD */ = {"$'\n'
  PBX_PKG_DEP_BLOCK+=$'\t\t\t'"isa = XCSwiftPackageProductDependency;"$'\n'
  PBX_PKG_DEP_BLOCK+=$'\t\t\t'"package = $RREF /* XCLocalSwiftPackageReference \"$PPATH\" */;"$'\n'
  PBX_PKG_DEP_BLOCK+=$'\t\t\t'"productName = $PPROD;"$'\n'
  PBX_PKG_DEP_BLOCK+=$'\t\t'"};"$'\n'
done

PBX_OUT="$DEST_ROOT/${PROJECT_NAME}.xcodeproj/project.pbxproj"
mkdir -p "$DEST_ROOT/${PROJECT_NAME}.xcodeproj/project.xcworkspace/xcshareddata"

cat > "$PBX_OUT" <<PBX_EOF
// !\$*UTF8*\$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 60;
	objects = {

/* Begin PBXBuildFile section */
${PBX_PKG_BF_BLOCK}		${BF_APP} /* ${PROJECT_NAME}App.swift in Sources */ = {isa = PBXBuildFile; fileRef = ${FR_APP} /* ${PROJECT_NAME}App.swift */; };
		${BF_CV} /* ContentView.swift in Sources */ = {isa = PBXBuildFile; fileRef = ${FR_CV} /* ContentView.swift */; };
		${BF_ASSETS} /* Assets.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = ${FR_ASSETS} /* Assets.xcassets */; };
		${BF_PREVIEW} /* Preview Assets.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = ${FR_PREVIEW} /* Preview Assets.xcassets */; };
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
		${FR_PRODUCT} /* ${PROJECT_NAME}.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = ${PROJECT_NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; };
		${FR_APP} /* ${PROJECT_NAME}App.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = ${PROJECT_NAME}App.swift; sourceTree = "<group>"; };
		${FR_CV} /* ContentView.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = ContentView.swift; sourceTree = "<group>"; };
		${FR_ASSETS} /* Assets.xcassets */ = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; };
		${FR_PREVIEW} /* Preview Assets.xcassets */ = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = "Preview Assets.xcassets"; sourceTree = "<group>"; };
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		${PH_FW} /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
${FW_FILE_LINES}			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		${G_FW} /* Frameworks */ = {
			isa = PBXGroup;
			children = (
			);
			name = Frameworks;
			sourceTree = "<group>";
		};
		${G_MAIN} = {
			isa = PBXGroup;
			children = (
				${G_SRC} /* ${PROJECT_NAME} */,
				${G_FW} /* Frameworks */,
				${G_PRODUCTS} /* Products */,
			);
			sourceTree = "<group>";
		};
		${G_PRODUCTS} /* Products */ = {
			isa = PBXGroup;
			children = (
				${FR_PRODUCT} /* ${PROJECT_NAME}.app */,
			);
			name = Products;
			sourceTree = "<group>";
		};
		${G_PREVIEW} /* Preview Content */ = {
			isa = PBXGroup;
			children = (
				${FR_PREVIEW} /* Preview Assets.xcassets */,
			);
			path = "Preview Content";
			sourceTree = "<group>";
		};
		${G_SRC} /* ${PROJECT_NAME} */ = {
			isa = PBXGroup;
			children = (
				${FR_APP} /* ${PROJECT_NAME}App.swift */,
				${FR_CV} /* ContentView.swift */,
				${FR_ASSETS} /* Assets.xcassets */,
				${G_PREVIEW} /* Preview Content */,
			);
			path = ${PROJECT_NAME};
			sourceTree = "<group>";
		};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		${NTARGET} /* ${PROJECT_NAME} */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = ${CL_T} /* Build configuration list for PBXNativeTarget "${PROJECT_NAME}" */;
			buildPhases = (
				${PH_SRC} /* Sources */,
				${PH_RES} /* Resources */,
				${PH_FW} /* Frameworks */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = ${PROJECT_NAME};
			packageProductDependencies = (
${DEP_LINES}			);
			productName = ${PROJECT_NAME};
			productReference = ${FR_PRODUCT} /* ${PROJECT_NAME}.app */;
			productType = "com.apple.product-type.application";
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		${PROJ} /* Project object */ = {
			isa = PBXProject;
			attributes = {
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1500;
				LastUpgradeCheck = 1500;
				TargetAttributes = {
					${NTARGET} = {
						CreatedOnToolsVersion = 15.0;
					};
				};
			};
			buildConfigurationList = ${CL_P} /* Build configuration list for PBXProject "${PROJECT_NAME}" */;
			compatibilityVersion = "Xcode 15.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = ${G_MAIN};
			packageReferences = (
${REF_LINES}			);
			productRefGroup = ${G_PRODUCTS} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				${NTARGET} /* ${PROJECT_NAME} */,
			);
		};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		${PH_RES} /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				${BF_PREVIEW} /* Preview Assets.xcassets in Resources */,
				${BF_ASSETS} /* Assets.xcassets in Resources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		${PH_SRC} /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				${BF_CV} /* ContentView.swift in Sources */,
				${BF_APP} /* ${PROJECT_NAME}App.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		${BC_PD} /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;
				CLANG_ANALYZER_NONNULL = YES;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_TESTABILITY = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = YES;
				GCC_DYNAMIC_NO_PIC = NO;
				GCC_OPTIMIZATION_LEVEL = 0;
				GCC_PREPROCESSOR_DEFINITIONS = (
					"DEBUG=1",
					"\$(inherited)",
				);
				IPHONEOS_DEPLOYMENT_TARGET = ${DEPLOYMENT_TARGET};
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
			};
			name = Debug;
		};
		${BC_PR} /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;
				CLANG_ANALYZER_NONNULL = YES;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = YES;
				IPHONEOS_DEPLOYMENT_TARGET = ${DEPLOYMENT_TARGET};
				MTL_FAST_MATH = YES;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_OPTIMIZATION_LEVEL = "-O";
				VALIDATE_PRODUCT = YES;
			};
			name = Release;
		};
		${BC_TD} /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_ASSET_PATHS = "\"${PROJECT_NAME}/Preview Content\"";
				ENABLE_PREVIEWS = YES;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				LD_RUNPATH_SEARCH_PATHS = (
					"\$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = ${MARKETING_VERSION};
				PRODUCT_BUNDLE_IDENTIFIER = ${BUNDLE_ID};
				PRODUCT_NAME = "\$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			};
			name = Debug;
		};
		${BC_TR} /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_ASSET_PATHS = "\"${PROJECT_NAME}/Preview Content\"";
				ENABLE_PREVIEWS = YES;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				LD_RUNPATH_SEARCH_PATHS = (
					"\$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = ${MARKETING_VERSION};
				PRODUCT_BUNDLE_IDENTIFIER = ${BUNDLE_ID};
				PRODUCT_NAME = "\$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			};
			name = Release;
		};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		${CL_P} /* Build configuration list for PBXProject "${PROJECT_NAME}" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				${BC_PD} /* Debug */,
				${BC_PR} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
		${CL_T} /* Build configuration list for PBXNativeTarget "${PROJECT_NAME}" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				${BC_TD} /* Debug */,
				${BC_TR} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
/* End XCConfigurationList section */

/* Begin XCLocalSwiftPackageReference section */
${PBX_PKG_REF_BLOCK}/* End XCLocalSwiftPackageReference section */

/* Begin XCSwiftPackageProductDependency section */
${PBX_PKG_DEP_BLOCK}/* End XCSwiftPackageProductDependency section */
	};
	rootObject = ${PROJ} /* Project object */;
}
PBX_EOF

print_ok "Wrote project.pbxproj"

# project.xcworkspace inside xcodeproj
cat > "$DEST_ROOT/${PROJECT_NAME}.xcodeproj/project.xcworkspace/contents.xcworkspacedata" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<Workspace
   version = "1.0">
   <FileRef
      location = "self:">
   </FileRef>
</Workspace>
EOF

# xcscheme
SCHEME_DIR="$DEST_ROOT/${PROJECT_NAME}.xcodeproj/xcshareddata/xcschemes"
mkdir -p "$SCHEME_DIR"
cat > "$SCHEME_DIR/${PROJECT_NAME}.xcscheme" <<SCHEME_EOF
<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1500"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "${NTARGET}"
               BuildableName = "${PROJECT_NAME}.app"
               BlueprintName = "${PROJECT_NAME}"
               ReferencedContainer = "container:${PROJECT_NAME}.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES"
      shouldAutocreateTestPlan = "YES">
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "${NTARGET}"
            BuildableName = "${PROJECT_NAME}.app"
            BlueprintName = "${PROJECT_NAME}"
            ReferencedContainer = "container:${PROJECT_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "${NTARGET}"
            BuildableName = "${PROJECT_NAME}.app"
            BlueprintName = "${PROJECT_NAME}"
            ReferencedContainer = "container:${PROJECT_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
SCHEME_EOF

print_ok "Wrote shared scheme"

# --- xcworkspace -------------------------------------------------------------
WS_DIR="$DEST_ROOT/${PROJECT_NAME}.xcworkspace"
mkdir -p "$WS_DIR"

WS_BODY=$'   <FileRef\n      location = "group:'"${PROJECT_NAME}"'.xcodeproj">\n   </FileRef>\n'
WS_BODY+=$'   <Group\n      location = "container:"\n      name = "Packages">\n'
WS_BODY+=$'      <Group\n         location = "container:"\n         name = "Common">\n'
WS_BODY+=$'         <FileRef\n            location = "group:Packages/Common/Core">\n         </FileRef>\n'
WS_BODY+=$'         <FileRef\n            location = "group:Packages/Common/DesignSystem">\n         </FileRef>\n'
WS_BODY+=$'      </Group>\n'
WS_BODY+=$'      <Group\n         location = "container:"\n         name = "Features">\n'

for ((fi = 0; fi < ${#FEATURES[@]}; fi++)); do
  f="${FEATURES[fi]}"
  WS_BODY+=$'         <FileRef\n            location = "group:Packages/Features/'"${f}"'">\n         </FileRef>\n'
done

WS_BODY+=$'      </Group>\n   </Group>\n'

cat > "$WS_DIR/contents.xcworkspacedata" <<WS_EOF
<?xml version="1.0" encoding="UTF-8"?>
<Workspace
   version = "1.0">
${WS_BODY}</Workspace>
WS_EOF

print_ok "Wrote ${PROJECT_NAME}.xcworkspace"

# --- summary -----------------------------------------------------------------
print_header "Done"
echo "  ${C_DIM}Root:${C_RESET}     $DEST_ROOT"
echo "  ${C_DIM}Open:${C_RESET}     open \"$WS_DIR\""
echo "  ${C_DIM}Resolve:${C_RESET}  xcodebuild -workspace \"$WS_DIR\" -scheme \"$PROJECT_NAME\" -resolvePackageDependencies"
echo ""
print_ok "Generator finished."
