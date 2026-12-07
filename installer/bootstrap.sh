#!/bin/bash
# CodeView's one-line installer: builds CodeView from source on this Mac and puts it in ~/Applications.
#
#   curl -fsSL https://raw.githubusercontent.com/Tai-Kimura/jui-codeview/main/installer/bootstrap.sh | bash
#   curl -fsSL …/bootstrap.sh | bash -s -- --ref <branch or tag>
#
# Options (each also an environment variable):
#   --src-dir DIR   where the source is kept (CODEVIEW_SRC_DIR, default ~/.jui-codeview)
#   --app-dir DIR   the folder CodeView.app goes in (CODEVIEW_APP_DIR, default ~/Applications; never /Applications)
#   --ref REF       a branch or tag other than main (CODEVIEW_REF)
#   -h, --help
# CODEVIEW_REPO: the repository to clone (tests give a file:// one; the default is the public repository).
# Tests only (each said in a line when given): CODEVIEW_LSOF (a stand-in for lsof), CODEVIEW_TEST_BREAK_SWAP=1 (putting
# the new app in fails).
#
# The checks and what moves or deletes call the system's commands by their full paths (/usr/bin, /bin, /usr/sbin), so a
# PATH with other tools first (GNU coreutils, say) does not change them; xcode-select, xcrun and git are found on PATH.
# It never uses sudo, never writes /Applications, never stops a process and never starts the app. It only updates a
# source folder it cloned itself (marked with git config codeview.installer). It deletes only its own temporary folder
# (the old CodeView.app goes there first, and comes back if the new one cannot be put in, or the run is stopped before
# the new one is in) and its own locks.
# Everything is inside one function called on the last line: a download cut off inside the function runs nothing.

codeview_install() {
  set -euo pipefail
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR \
    GIT_PREFIX GIT_NAMESPACE
  export GIT_TERMINAL_PROMPT=0

  local REPO_DEFAULT="https://github.com/Tai-Kimura/jui-codeview.git"
  local BUNDLE_ID="local.jui.codeview"
  local MIN_MACOS=14          # build.sh's -target arm64-apple-macos14.0 and LSMinimumSystemVersion
  local MIN_SDK=26            # the sources use APIs only in the macOS 26 SDK (SpeechAnalyzer)
  local repo="${CODEVIEW_REPO:-${REPO_DEFAULT}}"
  local src="${CODEVIEW_SRC_DIR-}"
  local appdir="${CODEVIEW_APP_DIR-}"
  local ref="${CODEVIEW_REF:-main}"
  local src_set="${CODEVIEW_SRC_DIR+1}" app_set="${CODEVIEW_APP_DIR+1}"

  say() { printf 'codeview-install: %s\n' "$*"; }
  [ -z "${CODEVIEW_LSOF-}" ] || say "試験用: lsof の代わりに ${CODEVIEW_LSOF} を使います"
  [ "${CODEVIEW_TEST_BREAK_SWAP-}" != "1" ] || say "試験用: 新しい CodeView を置くところで失敗させます"
  fail() { printf 'codeview-install: %s\n' "$*" >&2; exit 1; }
  usage() {
    cat <<'USAGE'
CodeView をソースからビルドして ~/Applications に入れます。
  bootstrap.sh [--src-dir DIR] [--app-dir DIR] [--ref REF]
  --src-dir DIR   ソースを置く場所（既定 ~/.jui-codeview、CODEVIEW_SRC_DIR）
  --app-dir DIR   CodeView.app を入れるフォルダ（既定 ~/Applications、CODEVIEW_APP_DIR。/Applications は使えません）
  --ref REF       main 以外の枝やタグを入れる（CODEVIEW_REF）
USAGE
  }

  while [ $# -gt 0 ]; do
    case "${1}" in
      -h|--help) usage; return 0 ;;
      --src-dir) [ $# -ge 2 ] || fail "--src-dir にフォルダを指定してください"; src="${2}"; src_set=1; shift 2 ;;
      --app-dir) [ $# -ge 2 ] || fail "--app-dir にフォルダを指定してください"; appdir="${2}"; app_set=1; shift 2 ;;
      --ref) [ $# -ge 2 ] && [ -n "${2}" ] || fail "--ref に枝かタグを指定してください"; ref="${2}"; shift 2 ;;
      *) fail "知らないオプションです: ${1}（-h で使い方）" ;;
    esac
  done
  # an empty value or one starting with ~ (not expanded inside quotes) is refused before anything else
  check_dir_arg() {
    case "${2}" in
      "") fail "${1} が空です" ;;
      "~"*) fail "${1} の ~ は展開されません。\$HOME/… のように書いてください: ${2}" ;;
    esac
  }
  if [ -n "${src_set}" ]; then check_dir_arg "ソースの置き場所" "${src}"; else src="${HOME}/.jui-codeview"; fi
  if [ -n "${app_set}" ]; then check_dir_arg "入れる先" "${appdir}"; else appdir="${HOME}/Applications"; fi
  case "${src}" in /*) ;; *) src="${PWD}/${src}" ;; esac
  case "${appdir}" in /*) ;; *) appdir="${PWD}/${appdir}" ;; esac
  # every trailing / off (one left behind would move the locks: ".../cv/.installing")
  while :; do case "${src}" in */) src="${src%/}" ;; *) break ;; esac; done
  while :; do case "${appdir}" in */) appdir="${appdir%/}" ;; *) break ;; esac; done
  [ -n "${src}" ] && [ -n "${appdir}" ] || fail "置き場所か入れる先が空です"
  # a . or .. in the path is refused: behind a folder that is not there yet, a .. cannot be resolved and checked
  local d
  for d in "${src}" "${appdir}"; do
    case "${d}/" in */./*|*/../*) fail ". や .. を含まない絶対パスで指定してください: ${d}" ;; esac
  done
  case "${ref}" in -*) fail "--ref の値が - で始まっています: ${ref}" ;; esac
  local dest="${appdir}/CodeView.app"

  # 1. what this Mac needs
  [ "$(/usr/bin/uname -s)" = "Darwin" ] || fail "CodeView は macOS 専用です"
  [ "$(/usr/bin/uname -m)" = "arm64" ] || [ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || true)" = "1" ] \
    || fail "CodeView は Apple silicon の Mac 専用です"
  local ver major
  ver="$(/usr/bin/sw_vers -productVersion 2>/dev/null || true)"; major="${ver%%.*}"
  case "${major}" in ''|*[!0-9]*) fail "macOS の版が読めません（macOS ${MIN_MACOS} 以降が要ります）" ;; esac
  [ "${major}" -ge "${MIN_MACOS}" ] || fail "macOS ${MIN_MACOS} 以降が要ります（この Mac は ${ver}）"
  # the Command Line Tools: /usr/bin/swiftc and /usr/bin/git are there without them (they only offer to install), so
  # the tools are found through xcode-select -p and its xcrun; git is not called before this passes
  local no_clt="Command Line Tools がありません。xcode-select --install で入れてから、もう一度流してください"
  # (xcrun is only in /usr/bin: neither the Command Line Tools nor Xcode have one; it is called only once the folder
  # xcode-select names is there, and its first error line is added when it fails: a licence not agreed to, say)
  local dev sdk xcrun
  dev="$(xcode-select -p 2>/dev/null)" || fail "${no_clt}"
  [ -n "${dev}" ] && [ -d "${dev}" ] || fail "${no_clt}"
  xcrun="$(command -v xcrun || true)"
  [ -n "${xcrun}" ] || fail "${no_clt}"
  xcrun_or_fail() {
    local out
    if out="$(DEVELOPER_DIR="${dev}" "${xcrun}" "$@" 2>&1 >/dev/null)"; then return 0; fi
    fail "${no_clt}（xcrun: $(printf '%s\n' "${out}" | /usr/bin/head -n 1)）"
  }
  xcrun_or_fail --find swiftc
  xcrun_or_fail --find git
  xcrun_or_fail --sdk macosx --show-sdk-version
  sdk="$(DEVELOPER_DIR="${dev}" "${xcrun}" --sdk macosx --show-sdk-version 2>/dev/null)" || fail "${no_clt}"
  case "${sdk%%.*}" in ''|*[!0-9]*) fail "macOS の SDK の版が読めません（${sdk}）" ;; esac
  if [ "${sdk%%.*}" -lt "${MIN_SDK}" ]; then
    case "${dev}" in
      *.app/Contents/Developer) fail "選ばれている Xcode（${dev}）の SDK は ${sdk} です（macOS ${MIN_SDK} の SDK が要ります）。Xcode を新しくするか、Command Line Tools ${MIN_SDK} 以降に切り替えてから（sudo xcode-select -s /Library/Developer/CommandLineTools）、もう一度流してください（macOS が古いと、新しい物が入らないことがあります）" ;;
      *) fail "Command Line Tools が古いです（macOS ${MIN_SDK} の SDK が要ります。今は ${sdk}）。ソフトウェア・アップデートで新しくしてから、もう一度流してください（macOS が古いと、新しい物が入らないことがあります）" ;;
    esac
  fi
  local LSOF="${CODEVIEW_LSOF:-/usr/sbin/lsof}"
  [ -x "${LSOF}" ] || fail "CodeView が動いているかを確かめる lsof を使えません: ${LSOF}"

  # never /Applications: by the path as given, as resolved (~/Applications may be a link to it), and by the folder
  # itself (device and inode: /applications, //Applications and /System/Volumes/Data/Applications are the same one)
  real_dir() {   # the real path of a folder that may not exist yet: its nearest existing parent resolved
    local p="${1}" rest="" r
    while [ ! -d "${p}" ]; do rest="/$(/usr/bin/basename "${p}")${rest}"; p="$(/usr/bin/dirname "${p}")"; done
    r="$(cd -P "${p}" && pwd -P)" || return 1
    printf '%s%s\n' "${r}" "${rest}"
  }
  is_id() { case "${1}" in [0-9]*:[0-9]*) case "${1}" in *[!0-9:]*|*:*:*) return 1 ;; esac ;; *) return 1 ;; esac; }
  local SYS_APPS
  SYS_APPS="$(/usr/bin/stat -L -f '%d:%i' /Applications 2>/dev/null || true)"
  # $1: the folder, $2: its option, $3: what may not be done there (入れません / ソースを置けません)
  not_system_apps() {
    local f="${1}" opt="${2}" no="${3}" r p id
    r="$(real_dir "${f}")" || fail "${opt} のパスが読めません: ${f}"
    case "${f}/" in /Applications/*) fail "/Applications には${no}（sudo を使わないため）。${opt} で自分のフォルダを指定してください" ;; esac
    case "${r}/" in /Applications/*) fail "${f} は /Applications を指しています。/Applications には${no}（${opt} で別のフォルダを）" ;; esac
    is_id "${SYS_APPS}" || fail "${opt} の場所を確かめられません（/Applications を読めません）。止めます"
    for p in "${f}" "${r}"; do
      while :; do
        if [ -e "${p}" ]; then
          id="$(/usr/bin/stat -L -f '%d:%i' "${p}" 2>/dev/null || true)"
          is_id "${id}" || fail "${opt} の場所を確かめられません（${p} を読めません）。止めます"
          [ "${id}" != "${SYS_APPS}" ] || fail "${f} は /Applications と同じフォルダか、その中です。/Applications には${no}（${opt} で別のフォルダを）"
        fi
        [ "${p}" != "/" ] && [ -n "${p}" ] || break
        p="$(/usr/bin/dirname "${p}")"
      done
    done
  }
  not_system_apps "${appdir}" --app-dir "入れません"
  not_system_apps "${src}" --src-dir "ソースを置けません"

  bundle_id() { /usr/bin/plutil -extract CFBundleIdentifier raw -o - "${1}/Contents/Info.plist" 2>/dev/null || true; }
  # 0: some process runs the app's executable (by the file, not by a name); 1: none; 2: it could not be told
  is_running() {
    local exe="${1}/Contents/MacOS/CodeView" out rc
    [ -e "${exe}" ] || return 1
    if out="$("${LSOF}" -t -- "${exe}" 2>/dev/null)"; then rc=0; else rc=$?; fi
    if [ "${rc}" -eq 0 ] && [ -n "${out}" ]; then return 0; fi
    if [ "${rc}" -eq 1 ] && [ -z "${out}" ]; then return 1; fi
    return 2      # 0 with nothing said, or anything else: it could not be told
  }
  check_dest() {   # the app folder holds nothing, or a CodeView that is not running
    [ -e "${dest}" ] || [ -L "${dest}" ] || return 0
    if [ -L "${dest}" ]; then
      case "$(/usr/bin/readlink "${dest}")" in
        /*) ;;
        *) fail "${dest} は相対のシンボリックリンクです。触らずに止めます（--app-dir で別の場所を指定できます）" ;;
      esac
    fi
    [ "$(bundle_id "${dest}")" = "${BUNDLE_ID}" ] \
      || fail "${dest} に CodeView ではない物があります。触らずに止めます（--app-dir で別の場所を指定できます）"
    local rc=0
    is_running "${dest}" || rc=$?
    case "${rc}" in
      0) fail "CodeView が動いています。CodeView を終了してから、もう一度流してください" ;;
      1) ;;
      *) fail "CodeView が動いているかを確かめられません。入れ替えずに止めます" ;;
    esac
  }
  # before the source is touched: when it would stop here, nothing has been made or changed
  check_dest

  # one run at a time: a lock next to the source folder, and one in the app folder below (only ours are removed)
  stale_lock() {
    fail "別のインストールが動いています（印 ${1}）。ほかに流していないのに出る時は、前の回が途中で止まった印です。rmdir \"${1}\" で消してから、もう一度流してください${2-}"
  }
  take_lock() {   # $1: the lock; 0 when taken; a lock already there is another run's (or a stale one)
    /bin/mkdir "${1}" 2>/dev/null && return 0
    [ ! -e "${1}" ] || stale_lock "${1}" "${2-}"
    fail "$(/usr/bin/dirname "${1}") に書けません（印 ${1} を作れません）"
  }
  /bin/mkdir -p "$(/usr/bin/dirname "${src}")"
  not_system_apps "${src}" --src-dir "ソースを置けません"     # again, now that its parent is there and resolves
  CODEVIEW_INSTALL_TMP=""
  CODEVIEW_INSTALL_DONE=""
  CODEVIEW_INSTALL_DEST="${dest}"
  CODEVIEW_INSTALL_LOCK2=""
  CODEVIEW_INSTALL_LOCK=""
  take_lock "${src}.installing"
  CODEVIEW_INSTALL_LOCK="${src}.installing"
  trap 'codeview_cleanup' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 129' HUP

  # 2. the source: cloned here, or one this installer cloned (marked) brought up to date
  if [ ! -e "${src}" ]; then
    say "ソースを取ってきます: ${src}"
    git clone --quiet -c codeview.installer=1 --origin origin --depth 1 --branch "${ref}" -- "${repo}" "${src}" \
      || fail "ソースを取ってこられません（${repo} の ${ref}）。ネットワークと --ref を確かめてください"
  else
    [ -d "${src}/.git" ] || fail "${src} に CodeView のリポジトリではない物があります。触らずに止めます（--src-dir で別の場所を指定できます）"
    local origin mark st
    # as written in the clone (remote get-url gives it after url.*.insteadOf, which differs for those who set one)
    origin="$(git -C "${src}" config --local --get remote.origin.url 2>/dev/null || true)"
    [ "${origin%.git}" = "${repo%.git}" ] \
      || fail "${src} は別のリポジトリです（origin: ${origin:-なし}）。触らずに止めます（--src-dir で別の場所を指定できます）"
    mark="$(git -C "${src}" config --local --get codeview.installer 2>/dev/null || true)"
    [ "${mark}" = "1" ] \
      || fail "${src} はこのインストーラーが作った置き場所ではありません。触らずに止めます（自分の clone は ./build.sh でビルドできます。このインストーラーが作った物なら、フォルダを消してからもう一度流してください）"
    st="$(git --no-optional-locks -C "${src}" status --porcelain 2>/dev/null)" || fail "${src} の状態が読めません。触らずに止めます"
    [ -z "${st}" ] || fail "${src} に手元の変更があります。触らずに止めます（変更を片付けてから、もう一度）"
    say "ソースを最新にします: ${src}"
    git -C "${src}" fetch --quiet --depth 1 origin "${ref}" \
      || fail "ソースを取ってこられません（${repo} の ${ref}）。ネットワークと --ref を確かめてください"
    git -C "${src}" reset --quiet --hard FETCH_HEAD
  fi
  local rev
  rev="$(git -C "${src}" rev-parse --short HEAD)"

  # another run's lock in the app folder is seen before the build too (it is taken after the build, below)
  [ ! -e "${appdir}/.codeview-install.lock" ] || stale_lock "${appdir}/.codeview-install.lock" "（ソースはもう最新になっています。アプリは入れ替えていません）"

  # 3. the build (what it makes goes in the source's build/; signed as build.sh does), with the compiler and the SDK
  # checked above: xcode-select -p's, not a swiftc earlier on PATH or an SDKROOT set by hand
  say "ビルドします（数分かかります）"
  (cd "${src}" && /usr/bin/env -u SDKROOT PATH="/usr/bin:/bin:/usr/sbin:/sbin:${PATH}" ./build.sh)
  local built="${src}/build/CodeView.app"
  [ "$(bundle_id "${built}")" = "${BUNDLE_ID}" ] && [ -x "${built}/Contents/MacOS/CodeView" ] \
    || fail "ビルドした物が見つかりません: ${built}"
  /usr/bin/codesign --verify --strict "${built}" 2>/dev/null || fail "ビルドした物の署名を確かめられません: ${built}"

  # 4. put it in: the new one next to it; the old one aside into our temporary folder; the new one in; the old one
  # back if that fails; then the temporary folder (with the old one) removed
  not_system_apps "${appdir}" --app-dir "入れません"
  /bin/mkdir -p "${appdir}"
  not_system_apps "${appdir}" --app-dir "入れません"     # again, now that it is there and resolves
  take_lock "${appdir}/.codeview-install.lock" "（ソースの更新とビルドは済んでいます。アプリは入れ替えていません）"
  CODEVIEW_INSTALL_LOCK2="${appdir}/.codeview-install.lock"
  local left
  for left in "${appdir}"/.codeview-install.??????; do
    [ ! -e "${left}" ] || say "前の回が残したフォルダがあります（前の CodeView が入っていることがあります。自動では消しません）: ${left}"
  done
  check_dest
  CODEVIEW_INSTALL_TMP="$(/usr/bin/mktemp -d "${appdir}/.codeview-install.XXXXXX")"
  local tmp="${CODEVIEW_INSTALL_TMP}"
  /bin/mkdir "${tmp}/new" "${tmp}/old"
  /usr/bin/ditto "${built}" "${tmp}/new/CodeView.app"
  put_back() {   # the old app back where it was; kept in the temporary folder (and said) if it cannot be
    if [ -e "${tmp}/old/CodeView.app" ] && ! [ -e "${dest}" ] && ! [ -L "${dest}" ]; then
      /bin/mv "${tmp}/old/CodeView.app" "${dest}" && return 0
    fi
    if [ -e "${tmp}/old/CodeView.app" ]; then
      fail "前の CodeView を戻せませんでした。${tmp}/old/CodeView.app にあります"
    fi
  }
  if [ -e "${dest}" ] || [ -L "${dest}" ]; then
    check_dest
    /bin/mv "${dest}" "${tmp}/old/CodeView.app"
    local rc=0
    is_running "${tmp}/old/CodeView.app" || rc=$?
    case "${rc}" in
      1) ;;
      0) put_back; fail "CodeView が動いています。CodeView を終了してから、もう一度流してください" ;;
      *) put_back; fail "CodeView が動いているかを確かめられません。入れ替えずに止めます" ;;
    esac
  fi
  if [ -e "${dest}" ] || [ -L "${dest}" ] || [ "${CODEVIEW_TEST_BREAK_SWAP-}" = "1" ] || ! /bin/mv "${tmp}/new/CodeView.app" "${dest}"; then
    put_back
    fail "新しい CodeView を置けませんでした。前の物はそのままです"
  fi
  CODEVIEW_INSTALL_DONE=1

  say "入れました: ${dest}（${rev}）"
  say "起動: open \"${dest}\""
}

# On any exit (a Ctrl-C, TERM or HUP too): the old app back if the run stopped between moving it aside and putting the
# new one in; then our temporary folder (the exact mktemp result, unless an old app is still in it) and our locks,
# nothing else. Further signals are ignored while it runs, and it goes on past a failure, so the locks are always removed.
codeview_cleanup() {
  trap '' INT TERM HUP
  set +e
  local t="${CODEVIEW_INSTALL_TMP-}" d="${CODEVIEW_INSTALL_DEST-}" l done="${CODEVIEW_INSTALL_DONE-}"
  case "${t}" in
    /*/.codeview-install.??????)
      # the new app already moved in (stopped just before the mark was set): the swap is done
      if [ -z "${done}" ] && [ -d "${t}/new" ] && ! [ -e "${t}/new/CodeView.app" ] && [ -n "${d}" ] && [ -e "${d}" ]; then done=1; fi
      if [ -z "${done}" ] && [ -e "${t}/old/CodeView.app" ] && [ -n "${d}" ] && ! [ -e "${d}" ] && ! [ -L "${d}" ]; then
        /bin/mv "${t}/old/CodeView.app" "${d}" && printf 'codeview-install: 途中で止まったので、前の CodeView を戻しました: %s\n' "${d}" >&2
      fi
      if [ -z "${done}" ] && [ -e "${t}/old/CodeView.app" ]; then
        printf 'codeview-install: 前の CodeView を残しました（自動では消しません）: %s\n' "${t}/old/CodeView.app" >&2
      elif [ -d "${t}" ] && ! /bin/rm -rf -- "${t}"; then
        printf 'codeview-install: 一時のフォルダを消せませんでした: %s\n' "${t}" >&2
      fi ;;
  esac
  for l in "${CODEVIEW_INSTALL_LOCK2-}" "${CODEVIEW_INSTALL_LOCK-}"; do
    case "${l}" in
      /*/.codeview-install.lock|/*.installing) [ ! -d "${l}" ] || /bin/rmdir -- "${l}" 2>/dev/null || printf 'codeview-install: 印を消せませんでした: %s\n' "${l}" >&2 ;;
    esac
  done
}

{ codeview_install "$@"; }
