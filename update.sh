#!/usr/bin/env -S nix develop .#update -c bash

getLatest() {
    major_ver="$1"
    owner="$2"
    repo="$3"

    declare -a curl_args=(-sSfL -H "Accept: application/vnd.github+json")
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        curl_args+=(-H "Authorization: Bearer $GITHUB_TOKEN")
    fi

    local releases
    if ! releases=$(curl "${curl_args[@]}" "https://api.github.com/repos/$owner/$repo/releases?per_page=100"); then
        echo "Failed to fetch releases for $owner/$repo" >&2
        return 1
    fi

    declare -a versions
    readarray -t versions <<< "$(jq -r '.[] | select(.prerelease | not) | .tag_name' <<< "$releases")"

    regex_pattern="^$major_ver.*"

    for version in "${versions[@]}"; do
        if [[ "$version" =~ $regex_pattern ]]; then
            echo "$version"
            return
        fi
    done
}

updatePackage() {
    major_ver="$1"
    owner="$2"
    repo="$3"
    do_commit="${4:-false}"

    current_version=$(nix eval --raw ".#$repo.version")
    new_version=$(getLatest "$major_ver" "$owner" "$repo")

    if [[ -z "$new_version" ]]; then
        echo "Could not determine latest $repo version matching '$major_ver', skipping" >&2
        return 1
    fi

    if [[ "$new_version" != "v$current_version" ]]; then
        if [[ "$repo" = "pcs" ]]; then
            updateGems
        fi

        nix-update --version "$new_version" --flake "$repo"

        if [[ "$do_commit" != "false" ]]; then
            git add "./pkgs/$repo"
            git commit -m "$repo: $current_version -> $(nix eval --raw ".#$repo.version")"
        fi
    fi
}

if [[ "$1" == "--commit" ]]; then
    head_before=$(git rev-parse HEAD)

    git config --global user.name 'github-actions[bot]'
    git config --global user.email '41898282+github-actions[bot]@users.noreply.github.com'

    updatePackage "Pacemaker-3" "ClusterLabs" "pacemaker" --commit
    updatePackage "v0.12" "ClusterLabs" "pcs" --commit
    nix-update --flake "pcs-web-ui" --commit
    nix-update --flake "resource-agents" --commit

    git restore .

    if [[ "$(git rev-parse HEAD)" != "$head_before" ]]; then
        nix flake update
        git commit -am "chore: update flake.lock"
    fi
else
    updatePackage "Pacemaker-3" "ClusterLabs" "pacemaker"
    updatePackage "v0.12" "ClusterLabs" "pcs"
    nix-update --flake "pcs-web-ui"
    nix-update --flake "resource-agents"
fi
