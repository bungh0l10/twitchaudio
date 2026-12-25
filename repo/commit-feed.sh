#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -ne 3 ]]; then
  printf 'Usage: %s <branch> <feed-path> <message>\n' "$0" >&2
  exit 1
fi

branch="$1"
feed_path="$2"
message="$3"

case "${branch}:${feed_path}" in
  develop:repo/beta.xml|main:repo/repo.xml) ;;
  *) printf '%s\n' "Unsupported branch/feed combination" >&2; exit 1 ;;
esac

git ls-files --error-unmatch "${feed_path}" > /dev/null
if git diff --quiet HEAD -- "${feed_path}"; then
  printf '%s\n' "No changes to commit"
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
# Include only the feed, and reject concurrent branch changes atomically.
expected_head="$(git rev-parse HEAD)"
contents="$(base64 -w 0 "${feed_path}")"
gh api graphql \
  -f repository="${GITHUB_REPOSITORY}" \
  -f branch="${branch}" \
  -f expectedHeadOid="${expected_head}" \
  -f path="${feed_path}" \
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
        commit { url }
      }
    }' \
  --jq '.data.createCommitOnBranch.commit.url'
