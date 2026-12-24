#!/bin/sh
# Test, bundle and publish the worker to the Pages project. Run from this directory with Node 22.13 or later.
# A failing test stops the deployment.
set -eu
node --test worker.test.mjs > /dev/null 2>&1 || { echo 'worker tests failed, nothing deployed'; exit 1; }
npx --yes esbuild@latest worker.mjs --bundle --format=esm --outfile=dist/_worker.js
npx --yes wrangler@latest pages deploy dist --project-name=english-example-library --branch=main --commit-dirty=true
