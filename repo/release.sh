#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -ne 4 ]]; then
  printf 'Usage: %s <repo.xml> <version> <zipfile> <url>\n' "$0" >&2
  exit 1
fi

repofile="$1"
version="$2"
zipfile="$3"
url="$4"

if [[ ! -f "${repofile}" ]]; then
  printf 'Repo file not found: %s\n' "${repofile}" >&2
  exit 1
fi

if [[ ! -f "${zipfile}" ]]; then
  printf 'ZIP file not found: %s\n' "${zipfile}" >&2
  exit 1
fi

plugin='/extensions/plugins[1]/plugin[1]'
if ! plugin_count="$(xmlstarlet sel -t -v "count(${plugin})" < "${repofile}")"; then
  printf '%s\n' 'Failed to parse XML' >&2
  exit 1
fi

if [[ "${plugin_count}" != 1 ]]; then
  printf '%s\n' 'Invalid XML structure: plugins/plugin missing' >&2
  exit 1
fi

sha1="$(sha1sum < "${zipfile}")"
sha1="${sha1%% *}"
full_url="${url%/}/${zipfile##*/}"

# Only replace the feed after the complete XML update succeeds.
tempfile="$(mktemp "${repofile}.XXXXXX")"
trap 'rm -f -- "${tempfile}"' EXIT

xmlstarlet ed -P \
  -s "${plugin}[not(@version)]" -t attr -n version -v "${version}" \
  -u "${plugin}/@version" -v "${version}" \
  -s "${plugin}[not(sha)]" -t elem -n sha -v "${sha1}" \
  -u "${plugin}/sha[1]" -v "${sha1}" \
  -s "${plugin}[not(url)]" -t elem -n url -v "${full_url}" \
  -u "${plugin}/url[1]" -v "${full_url}" \
  < "${repofile}" > "${tempfile}"

chmod --reference="${repofile}" "${tempfile}"
mv -- "${tempfile}" "${repofile}"

printf 'version=%s sha1=%s url=%s\n' "${version}" "${sha1}" "${full_url}"
