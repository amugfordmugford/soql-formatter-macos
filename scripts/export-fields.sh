#!/bin/bash
# Exports object and field names from a Salesforce org for SOQL Formatter to import.
# It reads only object descriptions, never records.

set -u

if [ $# -lt 2 ]; then
  echo "Usage: $0 <org alias or username> <Object> [Object ...]"
  echo "Example: $0 my-org Contact Account Opportunity"
  echo
  echo "To see your orgs, run: sf org list"
  echo "To log in to one, run: sf org login web --alias my-org"
  exit 1
fi

if ! command -v sf >/dev/null 2>&1; then
  echo "The Salesforce CLI (sf) isn't installed or isn't on your PATH." >&2
  exit 1
fi

org="$1"
shift
# The app uses the folder name as the org name.
folder="${SOQL_FIELDS_DIR:-$HOME/Downloads/Salesforce Fields}/${org//\//-}"
mkdir -p "$folder" || exit 1
work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT

exported=0
failed=0
for object in "$@"; do
  if ! [[ "$object" =~ ^[A-Za-z][A-Za-z0-9_]*$ ]]; then
    echo "  Skipped: $object isn't an object API name"
    failed=$((failed + 1))
    continue
  fi
  # Export to a temporary file first, so a failure never replaces a good export.
  if sf sobject describe --sobject "$object" --target-org "$org" --json >"$work/out.json" 2>"$work/err.txt"; then
    mv "$work/out.json" "$folder/$object.json"
    echo "  Exported: $object"
    exported=$((exported + 1))
  else
    message="$(sed -n 's/^ *"message": "\(.*\)",*$/\1/p' "$work/out.json" | head -1)"
    echo "  Failed: $object. ${message:-$(head -1 "$work/err.txt")}"
    failed=$((failed + 1))
  fi
done

echo
echo "$exported exported, $failed failed."
if [ "$exported" -gt 0 ]; then
  echo "In SOQL Formatter, import this folder: $folder"
fi
[ "$failed" -eq 0 ]
