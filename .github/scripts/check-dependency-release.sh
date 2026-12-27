#!/usr/bin/env bash
# Decides whether the commits since the current version's tag may be released
# as a patch version without a human looking at them.
set -euo pipefail

echo "release=false" >> "$GITHUB_OUTPUT"

current=$(sed -n 's/.*VERSION = "\(.*\)".*/\1/p' lib/gepub/version.rb)
tag="v${current}"
if ! git rev-parse -q --verify "refs/tags/${tag}" > /dev/null; then
  echo "Version ${current} is not tagged yet; leaving it to a manual release."
  exit 0
fi

if ! git merge-base --is-ancestor "${tag}" HEAD; then
  echo "${tag} is not part of the current history; leaving it to a manual release."
  exit 0
fi

commits=$(git log --first-parent --format=%H "${tag}..HEAD")
if [ -z "${commits}" ]; then
  echo "Nothing to release since ${tag}."
  exit 0
fi

# Never publish human-authored changes without a human deciding to release them.
# Changes confined to .github/ are the exception.
for commit in ${commits}; do
  # Without --no-renames, moving a file into .github/ would hide where it came from.
  files=$(git diff --name-only --no-renames "${commit}^1" "${commit}")
  outside=$(printf '%s\n' "${files}" | grep -v '^\.github/' || true)
  if [ -z "${outside}" ]; then
    continue
  fi

  author=$(git log -1 --format=%an "${commit}")
  if [ "${author}" != 'dependabot[bot]' ]; then
    echo "${commit} by ${author} changes files outside .github/; leaving it to a manual release."
    exit 0
  fi

  # The author name alone does not prove a commit is Dependabot-only:
  # a human can push extra commits to a Dependabot branch before the squash merge.
  unexpected=$(printf '%s\n' "${files}" | grep -vxE 'gepub\.gemspec|Gemfile' || true)
  if [ -n "${unexpected}" ]; then
    echo "${commit} touches files other than gepub.gemspec and Gemfile; leaving it to a manual release."
    exit 0
  fi
done

if ! git diff "${tag}..HEAD" -- gepub.gemspec | grep -E '^[+-][[:space:]]*s\.add_(runtime_)?dependency' > /dev/null; then
  echo "No runtime dependency change since ${tag}."
  exit 0
fi

IFS=. read -r major minor patch <<< "${current}"
next="${major}.${minor}.$((patch + 1))"
echo "Releasing ${next}."
echo "version=${next}" >> "$GITHUB_OUTPUT"
echo "release=true" >> "$GITHUB_OUTPUT"
