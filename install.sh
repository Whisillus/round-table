#!/usr/bin/env bash
set -euo pipefail

module=all
usage='Usage: bash install.sh [--module {all|skills|agents|agy|agy-plugin|codex}] [--overwrite]'
overwrite=false
while (( $# > 0 )); do
    case $1 in
        --module)
            if (( $# < 2 )); then
                printf 'Expected a module after --module.\n%s\n' "$usage" >&2
                exit 2
            fi
            case $2 in
                all|skills|agents|agy|agy-plugin|codex) module=$2 ;;
                *)
                    printf 'Invalid module: %s\n%s\n' "$2" "$usage" >&2
                    exit 2
                    ;;
            esac
            shift 2
            ;;
        --overwrite)
            overwrite=true
            shift
            ;;
        --help)
            printf '%s\nDefault module: all\n' "$usage"
            exit 0
            ;;
        *)
            printf 'Unknown argument: %s\n%s\n' "$1" "$usage" >&2
            exit 2
            ;;
    esac
done

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
if [[ $module != agy-plugin ]]; then
    target_dir=${ROUND_TABLE_INSTALL_DIR:-${HOME:?HOME must be set}/.agents}
    if [[ $target_dir != /* ]]; then
        printf 'Expected an absolute installation directory: %s\n' "$target_dir" >&2
        exit 2
    fi
fi
if [[ $module == agy || $module == agy-plugin ]]; then
    agy_plugin_dir=${ROUND_TABLE_AGY_PLUGIN_DIR:-${HOME:?HOME must be set}/.gemini/config/plugins/round-table}
    if [[ $agy_plugin_dir != /* ]]; then
        printf 'Expected an absolute Antigravity plugin directory: %s\n' "$agy_plugin_dir" >&2
        exit 2
    fi
fi
sources=()
targets=()
if [[ $module == agents || $module == all ]]; then
    sources+=("$repo_dir/agents/GLOBAL-AGENTS.md")
    targets+=("$target_dir/AGENTS.md")
fi
if [[ $module == codex ]]; then
    codex_home=${CODEX_HOME:-${HOME:?HOME must be set}/.codex}
    if [[ $codex_home != /* ]]; then
        printf 'Expected an absolute CODEX_HOME: %s\n' "$codex_home" >&2
        exit 2
    fi
    sources+=("$repo_dir/agy/plugin/rules/AGENTS.md")
    targets+=("$codex_home/AGENTS.md")
    for agent in perceval bedivere; do
        sources+=("$repo_dir/codex/agents/$agent.toml")
        targets+=("$codex_home/agents/$agent.toml")
    done
fi
if [[ $module == agy || $module == agy-plugin ]]; then
    agy_plugin_src="$repo_dir/agy/plugin"
    if [[ ! -d $agy_plugin_src || -L $agy_plugin_src || ! -f $agy_plugin_src/plugin.json ]]; then
        printf 'Expected an Antigravity plugin directory with plugin.json: %s\n' "$agy_plugin_src" >&2
        exit 1
    fi
    plugin_files=$(find "$agy_plugin_src" -mindepth 1 ! -type d | LC_ALL=C sort)
    while IFS= read -r source; do
        sources+=("$source")
        targets+=("$agy_plugin_dir/${source#"$agy_plugin_src/"}")
    done <<< "$plugin_files"
fi
if [[ $module == skills || $module == all || $module == agy || $module == codex ]]; then
    shopt -s nullglob dotglob
    skill_dirs=("$repo_dir"/skills/*)
    if (( ${#skill_dirs[@]} == 0 )); then
        printf 'No skills found in %s/skills\n' "$repo_dir" >&2
        exit 1
    fi
    for skill_dir in "${skill_dirs[@]}"; do
        if [[ ! -d $skill_dir || -L $skill_dir || ! -f $skill_dir/SKILL.md ]]; then
            printf 'Expected a skill directory with SKILL.md: %s\n' "$skill_dir" >&2
            exit 1
        fi
        # An assignment, unlike process substitution, lets set -e stop on a failed walk.
        skill_files=$(find "$skill_dir" -mindepth 1 ! -type d | LC_ALL=C sort)
        while IFS= read -r source; do
            sources+=("$source")
            targets+=("$target_dir/skills/${source#"$repo_dir/skills/"}")
        done <<< "$skill_files"
    done
fi

# Check the entire selection before copying so known conflicts cause no writes.
failed=false
copy_indices=()
for index in "${!sources[@]}"; do
    source=${sources[index]}
    target=${targets[index]}
    if [[ ! -f $source || ! -r $source || -L $source ]]; then
        printf 'Expected a readable regular source file: %s\n' "$source" >&2
        failed=true
        continue
    fi
    parent=$target
    invalid=false
    while [[ $parent != / ]]; do
        if [[ -L $parent ]]; then
            printf 'Refusing symbolic link in destination: %s\n' "$parent" >&2
            invalid=true
            break
        fi
        if [[ $parent != "$target" && -e $parent && ! -d $parent ]]; then
            printf 'Expected a destination directory: %s\n' "$parent" >&2
            invalid=true
            break
        fi
        parent=$(dirname -- "$parent")
    done
    if [[ $invalid == true ]]; then
        failed=true
        continue
    fi
    if [[ -e $target ]]; then
        if [[ ! -f $target ]]; then
            printf 'Expected a regular destination file: %s\n' "$target" >&2
            failed=true
            continue
        fi
        if cmp -s -- "$source" "$target"; then
            continue
        else
            status=$?
            if (( status != 1 )); then
                printf 'Cannot compare files: %s and %s (exit %s)\n' "$source" "$target" "$status" >&2
                failed=true
                continue
            fi
        fi
        if [[ $overwrite == false ]]; then
            printf 'Conflict: %s (use --overwrite to replace)\n' "$target" >&2
            failed=true
            continue
        fi
    fi
    copy_indices+=("$index")
done
if [[ $failed == true ]]; then
    exit 1
fi

# Bash 3.2 treats an empty "${array[@]}" as unbound under set -u.
for index in ${copy_indices[@]+"${copy_indices[@]}"}; do
    target=${targets[index]}
    mkdir -p -- "$(dirname -- "$target")"
    cp -- "${sources[index]}" "$target"
    printf 'Installed: %s\n' "$target"
done
printf 'Installation complete: %s file(s) copied.\n' "${#copy_indices[@]}"
