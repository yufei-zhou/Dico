#!/bin/bash
# Installs Dico, or updates it to the latest release:
#   curl -fsSL https://raw.githubusercontent.com/yufei-zhou/Dico/main/install.sh | bash
# INSTALL_DIR=<folder> puts it there instead; NO_LAUNCH=1 leaves it closed.
set -euo pipefail

REPO="yufei-zhou/Dico"
NAME="Dico"
ASSET="Dico.zip"
# Every release is signed with this certificate. A download signed any other way is refused, and because the
# signature never changes, macOS keeps Dico's permissions across updates.
REQUIREMENT='identifier "local.dico.Dico" and certificate leaf = H"7b929abdbae42f2f2a63141dee5e4b223c127742"'

fail() { echo "$1" >&2; exit 1; }

# (In a function, so that nothing runs until all of it has come down.)
main() {
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ] || fail "Dico 只支持 Apple 芯片（M1 或更新）的 Mac。"
  os=$(sw_vers -productVersion)
  [ "${os%%.*}" -ge 15 ] || fail "Dico 需要 macOS 15 或更新版本。"

  # An installed copy is updated where it is; a new one goes to /Applications, or ~/Applications without write access.
  if [ -n "${INSTALL_DIR:-}" ]; then
    DIR="$INSTALL_DIR"
  elif [ -d "$HOME/Applications/$NAME.app" ] || [ ! -w /Applications ]; then
    DIR="$HOME/Applications"
  else
    DIR="/Applications"
  fi
  mkdir -p "$DIR"
  DIR=$(cd "$DIR" && pwd -P)
  TARGET="$DIR/$NAME.app"

  # /releases/latest redirects to the newest release's tag.
  latest_url=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest")
  tag="${latest_url##*/}"
  version="${tag#v}"
  [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "找不到可用的版本。"

  installed=""
  if [ -d "$TARGET" ]; then
    installed=$(defaults read "$TARGET/Contents/Info" CFBundleShortVersionString 2>/dev/null || true)
  fi
  if [ "$installed" = "$version" ]; then
    echo "Dico 已是最新版本（${version}）。"
    exit 0
  fi

  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  echo "正在下载 Dico ${version}…"
  curl -fsSL -o "$tmp/$ASSET" "https://github.com/$REPO/releases/download/$tag/$ASSET"
  ditto -x -k "$tmp/$ASSET" "$tmp"
  codesign --verify --deep --strict -R="$REQUIREMENT" "$tmp/$NAME.app" 2>/dev/null || fail "签名校验失败，已取消安装。"

  # Only the copy being replaced is quit, and normally, so that it keeps what is open in it.
  running() { pgrep -f "^$TARGET/Contents/MacOS/"; }
  if pids=$(running); then
    # shellcheck disable=SC2086
    osascript -l JavaScript -e 'ObjC.import("AppKit"); function run(pids) {
      pids.forEach(p => { const a = $.NSRunningApplication.runningApplicationWithProcessIdentifier(Number(p)); if (!a.isNil()) a.terminate; });
    }' $pids >/dev/null 2>&1 </dev/null || true
    for _ in $(seq 1 40); do running >/dev/null || break; sleep 0.25; done
    if running >/dev/null; then fail "Dico 没有退出。请先退出它（菜单栏 Dico › Quit Dico），再运行一次。"; fi
  fi
  rm -rf "$TARGET"
  ditto "$tmp/$NAME.app" "$TARGET"
  # curl doesn't mark downloads as quarantined, but clear it in case anything did.
  xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true

  if [ -n "$installed" ]; then
    echo "已从 ${installed} 更新到 ${version}。"
    echo "更新后如果要求输入电脑密码来读取钥匙串，输入后请点「始终允许」。"
    # (Back as it was, without its window coming up.)
    [ "${NO_LAUNCH:-}" = 1 ] || open -g "$TARGET" --args -launchHidden YES
  else
    echo "已安装 Dico ${version} 到 ${DIR}。"
    echo "按提示允许「辅助功能」，再把 .mdx 词典拖进窗口；没有词典文件的话，按 ⌘, 打开设置，勾选 macOS 自带的词典。"
    [ "${NO_LAUNCH:-}" = 1 ] || open "$TARGET"
  fi
}

main
