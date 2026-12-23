#!/bin/zsh
set -e

if [[ -n "$CI_TAG" ]]; then
    xcrun --sdk macosx swift "$CI_PRIMARY_REPOSITORY_PATH/ci_scripts/SubmitToReview.swift"
fi
