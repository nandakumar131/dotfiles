#!/usr/bin/env bash

SEP=$'\x1f'

expand_home() { case "$1" in \~|\~/*) printf '%s\n' "$HOME${1#\~}" ;; *) printf '%s\n' "$1" ;; esac; }

worktrees() {
  local field path='' branch='' stale=''
  while IFS= read -r -d '' field; do
    case "$field" in
      'worktree '*) path=${field#worktree } ;;
      'branch refs/heads/'*) branch=${field#branch refs/heads/} ;;
      prunable*) stale=yes ;;
      '')
        case "$path" in
          ''|*"$SEP"*|*$'\n'*|*$'\r'*) ;;
          *) printf '%s%s%s%s%s\n' "$path" "$SEP" "$branch" "$SEP" "$stale" ;;
        esac
        path='' branch='' stale=''
        ;;
    esac
  done < <(git -C "$1" worktree list --porcelain -z 2>/dev/null)
}

valid_task() {
  [[ $1 =~ ^[a-z0-9]+(-[a-z0-9]+)*$ && ${#1} -le 48 ]]
}

task_label() {
  local project=$1 repo=$2 path=$3 branch=$4 slug digest
  slug=${branch#task/}
  if [[ "$branch" = task/* && "$path" = "$repo.worktrees/$slug" ]] && valid_task "$slug"; then
    printf '%s--%s\n' "$project" "$slug"
  else
    digest=$(printf '%s' "$path" | git -C "$repo" hash-object --stdin) || return 1
    printf '%s--wt--%.12s\n' "$project" "$digest"
  fi
}

menu_row() {
  local field
  for field; do
    case "$field" in *"$SEP"*|*$'\n'*|*$'\r'*) return 0 ;; esac
  done
  local IFS=$SEP
  printf '%s\n' "$*"
}

worktree_error() { printf 'rex-project: %s\n' "$*" >&2; return 1; }

remote_task_plan() {
  local project=$1 repo=$2 slug=$3 branch checkout ref stale label default
  valid_task "$slug" || { worktree_error 'use 1–48 lowercase letters/numbers separated by single hyphens'; return 1; }
  branch=task/$slug
  while IFS=$SEP read -r checkout ref stale; do
    [ "$ref" = "$branch" ] || continue
    [ -z "$stale" ] && [ -d "$checkout" ] || { worktree_error "$branch has a missing worktree: $checkout (repair or prune it in Git first)"; return 1; }
    label=$(task_label "$project" "$repo" "$checkout" "$branch") || return 1
    printf 'existing%s%s%s%s\n' "$SEP" "$checkout" "$SEP" "$label"
    return 0
  done < <(worktrees "$repo")
  checkout=$repo.worktrees/$slug
  [ ! -e "$checkout" ] && [ ! -L "$checkout" ] || { worktree_error "destination already exists: $checkout"; return 1; }
  if git -C "$repo" show-ref --verify --quiet "refs/heads/$branch"; then
    printf 'reuse\n'
  else
    if git -C "$repo" show-ref --verify --quiet refs/heads/main; then
      default=main
    elif git -C "$repo" show-ref --verify --quiet refs/heads/master; then
      default=master
    else
      default=$(git -C "$repo" symbolic-ref --quiet --short HEAD) || default=HEAD
    fi
    printf 'new%s%s\n' "$SEP" "$default"
  fi
}

remote_worktree_request() {
  local action=${1:-} path=${2:-} project=${3:-} host=${4:-} slug=${5:-} base=${6:-}
  local repo checkout branch stale label plan state detail commit common checkout_common
  command -v git >/dev/null 2>&1 || { worktree_error 'Git is required on the remote host'; return 1; }
  path=$(expand_home "$path")
  repo=$(git -C "$path" rev-parse --show-toplevel) || return 1
  case "$repo" in *"$SEP"*|*$'\n'*|*$'\r'*) worktree_error 'repository path cannot be represented in the picker'; return 1 ;; esac
  case "$action" in
    list)
      while IFS=$SEP read -r checkout branch stale; do
        [ "$checkout" != "$repo" ] && [ -z "$stale" ] && [ -d "$checkout" ] || continue
        label=$(task_label "$project" "$repo" "$checkout" "$branch") || return 1
        menu_row "$project  /  ${branch:-${checkout##*/} (detached)}  @$host" worktree "$label" "$checkout" task "$host" "${branch:-Detached HEAD} (remote)" "$project" "$repo"
      done < <(worktrees "$repo")
      menu_row "$project  /  + New task…  @$host" new '' "$repo" task "$host" 'Create or reopen a remote task worktree' "$project" "$repo"
      ;;
    plan) remote_task_plan "$project" "$repo" "$slug" ;;
    create)
      plan=$(remote_task_plan "$project" "$repo" "$slug") || return 1
      IFS=$SEP read -r state detail <<<"$plan"
      [ "$state" != existing ] || { worktree_error "task/$slug is now checked out at $detail; reopen it from the picker"; return 1; }
      branch=task/$slug
      checkout=$repo.worktrees/$slug
      if [ "$state" = reuse ]; then
        mkdir -p -- "${checkout%/*}" && git -C "$repo" worktree add "$checkout" "$branch" >&2 || return 1
      else
        [ -n "$base" ] || { worktree_error 'a base commit is required'; return 1; }
        commit=$(git -C "$repo" rev-parse --verify --end-of-options "$base^{commit}") || return 1
        mkdir -p -- "${checkout%/*}" && git -C "$repo" worktree add -b "$branch" "$checkout" "$commit" >&2 || return 1
      fi
      label=$(task_label "$project" "$repo" "$checkout" "$branch") || return 1
      printf '%s%s%s\n' "$checkout" "$SEP" "$label"
      ;;
    validate)
      [ "$repo" = "$path" ] || { worktree_error "not a worktree root: $path"; return 1; }
      common=$(git -C "$base" rev-parse --path-format=absolute --git-common-dir) || return 1
      checkout_common=$(git -C "$path" rev-parse --path-format=absolute --git-common-dir) || return 1
      [ "$common" = "$checkout_common" ] || { worktree_error "folder is no longer a worktree of $base: $path"; return 1; }
      ;;
    *) worktree_error "unknown worktree operation: $action"; return 1 ;;
  esac
}

if [[ -z ${BASH_SOURCE[0]:-} || ${BASH_SOURCE[0]} == "$0" ]]; then
  set -uo pipefail
  remote_worktree_request "$@"
fi
