#!/bin/zsh
set -e

xcrun --sdk macosx swift "$CI_PRIMARY_REPOSITORY_PATH/ci_scripts/Release.swift"
