#!/bin/sh
# Writes the PostHog project token from the POSTHOG_PROJECT_TOKEN secret environment
# variable into the gitignored Config/Secrets.xcconfig. Without it, builds send no analytics.
set -eu

if [ -n "${POSTHOG_PROJECT_TOKEN:-}" ]; then
    printf 'POSTHOG_PROJECT_TOKEN = %s\n' "$POSTHOG_PROJECT_TOKEN" > "$(dirname "$0")/../Config/Secrets.xcconfig"
fi
