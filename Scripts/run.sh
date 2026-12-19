#!/bin/bash
source "$(dirname "$0")/common.sh" || exit 1
./Scripts/build.sh -quiet
open "$app"
