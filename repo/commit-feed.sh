#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -ne 3 ]]; then
  printf 'Usage: %s <branch> <file-path> <message>\n' "$0" >&2
  exit 1
fi

branch="$1"
file_path="$2"
message="$3"

case "${branch}:${file_path}" in
  develop:repo/beta.xml|main:repo/repo.xml|main:install.xml) ;;
  *) printf '%s\n' "Unsupported branch/file combination" >&2; exit 1 ;;
esac

git ls-files --error-unmatch "${file_path}" > /dev/null
expected_head="$(git rev-parse HEAD)"
if git diff --quiet HEAD -- "${file_path}"; then
  printf '%s\n' "No changes to commit"
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf 'commit_oid=%s\n' "${expected_head}" >> "${GITHUB_OUTPUT}"
  fi
  exit 0
else
  diff_status="$?"
  if [[ "${diff_status}" -ne 1 ]]; then
    exit "${diff_status}"
  fi
fi

: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY must be set}"
: "${GH_TOKEN:?GH_TOKEN must be set}"

# GitHub signs createCommitOnBranch commits using the workflow token.
# Include only the selected release file and reject concurrent branch changes.
contents="$(base64 -w 0 "${file_path}")"
# GraphQL variables must remain literal for the API request.
# shellcheck disable=SC2016
commit_result="$(gh api graphql \
  -f repository="${GITHUB_REPOSITORY}" \
  -f branch="${branch}" \
  -f expectedHeadOid="${expected_head}" \
  -f path="${file_path}" \
  -f contents="${contents}" \
  -f message="${message}" \
  -f query='
    mutation ($repository: String!, $branch: String!, $expectedHeadOid: GitObjectID!,
              $path: String!, $contents: Base64String!, $message: String!) {
      createCommitOnBranch(input: {
        branch: {repositoryNameWithOwner: $repository, branchName: $branch},
        expectedHeadOid: $expectedHeadOid,
        message: {headline: $message},
        fileChanges: {additions: [{path: $path, contents: $contents}]}
      }) {
        commit { oid url }
      }
    }' \
  --jq '.data.createCommitOnBranch.commit | [.oid, .url] | @tsv')"

IFS=$'\t' read -r commit_oid commit_url <<< "${commit_result}"
if [[ ! "${commit_oid}" =~ ^[0-9a-f]{40}$ || -z "${commit_url}" ]]; then
  printf '%s\n' 'GitHub did not return a valid commit' >&2
  exit 1
fi

printf '%s\n' "${commit_url}"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  printf 'commit_oid=%s\n' "${commit_oid}" >> "${GITHUB_OUTPUT}"
fi
