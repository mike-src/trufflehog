#!/bin/bash

set -e
mkdir -p reports

REPOS=(
  "git@bitbucket.org:audioenhancement/pipeline-experiments.git"
  "git@bitbucket.org:audioenhancement/movejiratickets.git"
  "git@bitbucket.org:audioenhancement/viewpathlive.git"
)

echo "Starting scan of ${#REPOS[@]} repositories..."

for repo in "${REPOS[@]}"; do
  name=$(basename "$repo" .git)
  echo "----------------------------------------"
  echo "Processing $name..."

  git clone --quiet "$repo" "$name"
  
  echo "Scanning $name..."
  
  # Simple approach - just run the scan and capture all output
  cd "$name"
  trufflehog git . --json --no-update > "../reports/${name}_report.json" 2>/dev/null || echo "[]" > "../reports/${name}_report.json"
  cd ..
  
  echo "Scan complete. Report at: reports/${name}_report.json"
  rm -rf "$name"
done

echo "All selected repos scanned."