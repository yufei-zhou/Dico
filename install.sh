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

# A copy of Dico that can be started: its program is there, and every file in it is as it was signed…
intact() { [ -x "$1/Contents/MacOS/$NAME" ] && codesign --verify --deep --strict "$1" 2>/dev/null; }
# …with the certificate of the releases: what this script puts in place.
whole() { [ -x "$1/Contents/MacOS/$NAME" ] && codesign --verify --deep --strict -R="$REQUIREMENT" "$1" 2>/dev/null; }

tmp="" stage="" old="" reopen="" TARGET=""
# Puts the Dico that the swap had put aside back in its place: true if it is there again (or none was aside).
restore() {
  [ -n "$old" ] && [ -d "$old" ] || return 0
  rm -rf "$TARGET" 2>/dev/null || true
  [ ! -e "$TARGET" ] && mv "$old" "$TARGET" 2>/dev/null
}
# What to say of a Dico that could not be put back: where it is, whole, and how it gets back.
aside() { echo "没能把原来的 Dico 放回去。它完整地保存在隐藏文件夹 ${1}，再运行一次这条命令会先把它放回原位，也可以手动把它改名为 ${NAME}.app。"; }
# Whatever stops the script — an error, ⌃C, the Terminal closed —, the Dico that was there is there: back from where
# the swap had put it, if the swap was not finished, and open again if this run had quit it; and nothing of this run
# is left beside it. Where it cannot be put back, it stays where the swap had put it, and the script says where.
cleanup() {
  if [ -n "$old" ] && [ -d "$old" ]; then
    if whole "$TARGET"; then
      rm -rf "$old"
    elif ! restore; then
      aside "$old" >&2
    fi
  fi
  [ -z "$stage" ] || rm -rf "$stage"
  [ -z "$tmp" ] || rm -rf "$tmp"
  if [ -n "$reopen" ] && [ "${NO_LAUNCH:-}" != 1 ] && [ -d "$TARGET" ]; then open -g "$TARGET" --args -launchHidden YES || true; fi
}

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
  trap cleanup EXIT
  trap 'exit 130' INT TERM HUP

  # What an earlier run left when it was cut off in the middle of its swap (the Mac switched off, the Terminal
  # closed), or when it could not put the old Dico back: the Dico it had put aside goes back, before anything needs
  # the network, and its unfinished copy goes away. It goes back where no Dico is, and where the one that is there
  # cannot be started (a new version that came out damaged): what is aside is removed only once a Dico that works is
  # in place. (Not what another run of this script, still at work, has there.)
  for left in "$DIR"/."$NAME"-old-* "$DIR"/."$NAME"-new-*; do
    [ -d "$left" ] || continue
    pid="${left##*-}"
    if [[ "$pid" =~ ^[0-9]+$ ]] && [ "$pid" != "$$" ] && [[ "$(ps -p "$pid" -o comm= 2>/dev/null)" == *bash ]]; then continue; fi
    if [[ "$left" == */."$NAME"-old-* ]] && [ -x "$left/Contents/MacOS/$NAME" ] && ! intact "$TARGET"; then
      rm -rf "$TARGET" 2>/dev/null || true
      { [ ! -e "$TARGET" ] && mv "$left" "$TARGET"; } \
        || fail "原来的 Dico 保存在隐藏文件夹 ${left}，没能放回 ${TARGET}。请确认 ${DIR} 可以写入后再运行一次，或手动把它改名为 ${NAME}.app。"
      echo "已把上次留在一旁的 Dico 放回 ${TARGET}。"
    else
      rm -rf "$left"
    fi
  done

  # /releases/latest redirects to the newest release's tag.
  latest_url=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest") \
    || fail "连不上 GitHub，请检查网络后再运行一次。"
  tag="${latest_url##*/}"
  version="${tag#v}"
  [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "找不到可用的版本。"

  installed=""
  if [ -d "$TARGET" ]; then
    installed=$(defaults read "$TARGET/Contents/Info" CFBundleShortVersionString 2>/dev/null || true)
  fi
  # (The same version with a file missing or changed is not installed: it is put right.)
  if [ "$installed" = "$version" ]; then
    if intact "$TARGET"; then
      echo "Dico 已是最新版本（${version}）。"
      exit 0
    fi
    echo "已安装的 Dico ${version} 不完整，重新安装。"
    repaired=1
  fi

  kept="原来的 Dico 没有改动。"
  [ -e "$TARGET" ] || kept=""
  tmp=$(mktemp -d)
  echo "正在下载 Dico ${version}…"
  curl -fsSL -o "$tmp/$ASSET" "https://github.com/$REPO/releases/download/$tag/$ASSET" || fail "下载失败，已取消安装。${kept}"
  ditto -x -k "$tmp/$ASSET" "$tmp" || fail "下载的文件无法解开，已取消安装。${kept}"
  whole "$tmp/$NAME.app" || fail "签名校验失败，已取消安装。${kept}"

  # The new version goes beside the old one first and is checked there, so that a copy that fails — a full disk, a
  # folder that cannot be written — leaves the old one as it is, still running.
  stage="$DIR/.$NAME-new-$$"
  rm -rf "$stage"
  ditto "$tmp/$NAME.app" "$stage" || fail "无法把新版本写入 ${DIR}，已取消安装。${kept}"
  # curl doesn't mark downloads as quarantined, but clear it in case anything did.
  xattr -dr com.apple.quarantine "$stage" 2>/dev/null || true
  whole "$stage" || fail "新版本复制后校验失败，已取消安装。${kept}"

  # Only the copy being replaced is quit, and normally, so that it keeps what is open in it.
  running() { pgrep -f "^$TARGET/Contents/MacOS/"; }
  if pids=$(running); then
    # shellcheck disable=SC2086
    osascript -l JavaScript -e 'ObjC.import("AppKit"); function run(pids) {
      pids.forEach(p => { const a = $.NSRunningApplication.runningApplicationWithProcessIdentifier(Number(p)); if (!a.isNil()) a.terminate; });
    }' $pids >/dev/null 2>&1 </dev/null || true
    for _ in $(seq 1 40); do running >/dev/null || break; sleep 0.25; done
    if running >/dev/null; then fail "Dico 没有退出。请先退出它（右键点菜单栏图标 › Quit Dico），再运行一次。"; fi
    reopen=1
  fi
  # The swap is two renames in one folder: the old version aside, the new one in its place. If the second fails, or
  # the new version is not whole once in place, the old one is put back, and the script says what became of it: back
  # in its place, or — if that failed too — where it is kept. (Killed outright between the two, the script can do
  # nothing: its next run starts by putting back what it finds aside.)
  undo() {  # <what failed>
    [ -n "$old" ] || fail "$1"
    if restore; then old=""; fail "$1已恢复原来的 Dico。"; fi
    local where="$old"
    old=""
    fail "$1$(aside "$where")"
  }
  if [ -e "$TARGET" ]; then
    old="$DIR/.$NAME-old-$$"
    rm -rf "$old"
    mv "$TARGET" "$old" || { old=""; fail "无法替换 ${TARGET}，已取消安装。${kept}"; }
  fi
  { [ ! -e "$TARGET" ] && mv "$stage" "$TARGET"; } || undo "无法替换 ${TARGET}，已取消安装。"
  stage=""
  whole "$TARGET" || undo "新版本安装后校验失败，已取消安装。"
  [ -z "$old" ] || rm -rf "$old"
  old=""

  if [ -n "${repaired:-}" ]; then
    echo "已重新安装 Dico ${version}。"
    [ "${NO_LAUNCH:-}" = 1 ] || [ -z "$reopen" ] || open -g "$TARGET" --args -launchHidden YES
  elif [ -n "$installed" ]; then
    echo "已从 ${installed} 更新到 ${version}。"
    echo "更新后如果要求输入电脑密码来读取钥匙串，输入后请点「始终允许」。"
    # (Back as it was, without its window coming up.)
    [ "${NO_LAUNCH:-}" = 1 ] || open -g "$TARGET" --args -launchHidden YES
  else
    echo "已安装 Dico ${version} 到 ${DIR}。"
    echo "按提示允许「辅助功能」，再把 .mdx 词典拖进窗口；没有词典文件的话，按 ⌘, 打开设置，勾选 macOS 自带的词典。"
    [ "${NO_LAUNCH:-}" = 1 ] || open "$TARGET"
  fi
  reopen=""
}

main
