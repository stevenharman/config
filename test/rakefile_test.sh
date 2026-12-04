#!/usr/bin/env bash
# A fresh Mac's `rake` can be Apple's /usr/bin/rake (Ruby 2.6), which can't
# parse setup.rb. The Rakefile should hand off to Homebrew's rake instead.
set -uo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ ! -x /usr/bin/rake ]]; then
  echo "  (no /usr/bin/rake; skipping)"
  exit 0
fi

output="$(cd "$root" && /usr/bin/rake -T 2>&1)"
if [[ "$output" == *"rake install"* ]]; then
  exit 0
fi
echo "  ✗ /usr/bin/rake -T didn't list the tasks:"
printf '%s\n' "$output" | head -5 | sed 's/^/    /'
exit 1
