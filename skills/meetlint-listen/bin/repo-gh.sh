#!/bin/sh
# Reads GitHub for one of the repositories the meeting panel lets Claude read: its issues, pull requests, releases, CI
# runs and code search, through gh as the user is signed in. Only when the user turned it on in Meetlint's settings
# (MEETLINT_GITHUB=1), only the repository's own GitHub remote, and only commands that read.
#
# Usage: repo-gh.sh <repository> <command> [arguments]
#   command: issue list|view, pr list|view|diff|checks, release list|view, run list|view,
#            search issues|prs|code|commits, api <repos/OWNER/REPO/…> (GET only)
#   The repository must be one of MEETING_PANEL_REPOS (colon-separated), which the panel sets.
repo="$1"
group="$2"
verb="$3"
fail() { echo "Error: $*" >&2; exit 2; }

[ "$MEETLINT_GITHUB" = 1 ] || fail "reading GitHub is turned off in Meetlint's settings"
[ -n "$repo" ] && [ -n "$group" ] || fail "usage: repo-gh.sh <repository> <command> [arguments]"
command -v gh >/dev/null 2>&1 || fail "gh is not installed"

real=$(cd "$repo" 2>/dev/null && pwd -P) || fail "no such directory: $repo"
allowed=no
old_ifs=$IFS
IFS=:
for dir in $MEETING_PANEL_REPOS; do
    [ -n "$dir" ] || continue
    root=$(cd "$dir" 2>/dev/null && pwd -P) || continue
    case "$real/" in "$root"/*) allowed=yes ;; esac
done
IFS=$old_ifs
[ "$allowed" = yes ] || fail "$repo is not one of the repositories chosen for this meeting"

# OWNER/REPO from the origin remote, on github.com only.
url=$(git -C "$real" remote get-url origin 2>/dev/null) || fail "$repo has no origin remote"
case "$url" in
    https://github.com/*) slug=${url#https://github.com/} ;;
    git@github.com:*) slug=${url#git@github.com:} ;;
    ssh://git@github.com/*) slug=${url#ssh://git@github.com/} ;;
    *) fail "the origin remote of $repo is not on github.com" ;;
esac
slug=${slug%.git}
slug=${slug%/}
case "$slug" in
    */*/*|*[!A-Za-z0-9._/-]*|/*|*/) fail "cannot tell the GitHub repository from $url" ;;
    */*) ;;
    *) fail "cannot tell the GitHub repository from $url" ;;
esac

case "$group $verb" in
    "issue list"|"issue view"|"pr list"|"pr view"|"pr diff"|"pr checks"|"release list"|"release view"|"run list"|"run view") shift 3 ;;
    "search issues"|"search prs"|"search code"|"search commits") shift 3 ;;
    "api "*) shift 2 ;;
    *) fail "only these read: issue list|view, pr list|view|diff|checks, release list|view, run list|view, search issues|prs|code|commits, api (GET)" ;;
esac

# Nothing that writes, opens a browser, sends a body, or points at another repository or host.
for argument in "$@"; do
    case "$argument" in
        --web|-w|--web=*|-R|-R*|--repo|--repo=*|--hostname|--hostname=*|--input|--input=*|-X|-X*|--method|--method=*|\
        -f|-f*|-F|-F*|--field|--field=*|--raw-field|--raw-field=*|-H|-H*|--header|--header=*|--preview|--preview=*|\
        --exit-status|--log-failed=*|--output|--output=*|-o|-o*|--dir|--dir=*|--archive|--archive=*)
            fail "$argument is not allowed" ;;
        *://*|*github.com*|*repo:*|*org:*|*user:*|*owner:*)
            fail "only $slug can be read: $argument names another repository or site" ;;
    esac
done

export GH_PROMPT_DISABLED=1 GH_NO_UPDATE_NOTIFIER=1 GH_PAGER=cat PAGER=cat NO_COLOR=1 GH_HOST=github.com
case "$group" in
    api)
        path=$1
        [ -n "$path" ] || fail "api needs a path: repos/$slug/…"
        shift
        lower_path=$(printf '%s' "${path#/}" | tr 'A-Z' 'a-z')
        lower_slug=$(printf '%s' "$slug" | tr 'A-Z' 'a-z')
        case "$lower_path" in
            "repos/$lower_slug"|"repos/$lower_slug/"*|"repos/$lower_slug?"*) ;;
            *) fail "api reads only repos/$slug/…" ;;
        esac
        case "$path" in *..*) fail "api path must not contain .." ;; esac
        exec gh api --method GET "$path" "$@"
        ;;
    search)
        exec gh search "$verb" --repo "$slug" "$@"
        ;;
    *)
        exec gh "$group" "$verb" --repo "$slug" "$@"
        ;;
esac
