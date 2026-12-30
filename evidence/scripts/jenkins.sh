#!/usr/bin/env bash
set -euo pipefail
# Use on an isolated disposable Linux runner with the tools from jenkins-evidence.yml.
# Inputs: Jenkinsfile and the complete checkout at HEAD, plus the earlier Dockerfile.
export SOURCE_SHA="$(git rev-parse HEAD)"
export SHORT_HOME="$RUNNER_TEMP/jenkins"
export JENKINS_HOME="$SHORT_HOME/home"
export CAPTURE="$PWD/capture"
export TOOLS="$RUNNER_TEMP/tools"
export JENKINS_ADMIN_PASSWORD="$(openssl rand -hex 32)"
mkdir -p "$JENKINS_HOME/init.groovy.d" "$CAPTURE" "$SHORT_HOME/ref"
cp evidence/scripts/builds.groovy "$JENKINS_HOME/init.groovy.d/"
ln -sf "$TOOLS/terraform-1.16.4" "$TOOLS/terraform"
echo "Testing source $SOURCE_SHA"
date -u
java -Djenkins.install.runSetupWizard=false -Djava.awt.headless=true -jar "$SHORT_HOME/jenkins.war" --httpListenAddress=127.0.0.1 --httpPort=18888 > "$SHORT_HOME/controller.txt" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for i in $(seq 1 150); do
  if grep -qE 'Failed to execute script|Failed to execute.*groovy|Failed to initialize Jenkins|Failed to load.*plugin' "$SHORT_HOME/controller.txt"; then break; fi
  if test "$i" -ge 20 && test ! -f "$SHORT_HOME/ready"; then break; fi
  if test -f "$SHORT_HOME/finished"; then break; fi
  if ! kill -0 "$pid" || test -f "$SHORT_HOME/error"; then break; fi
  if ((i % 10 == 0)); then
    echo "Controller poll $i"
    find "$JENKINS_HOME/jobs" -name build.xml -printf '%P\n' || true
  fi
  sleep 4
done
for f in "$CAPTURE"/*.txt; do test -f "$f" && cat "$f"; done
if ! test -f "$SHORT_HOME/finished"; then
  grep -Ei 'Exception|error|failure|SEVERE|failed|groovy:[0-9]+|unable to resolve' "$SHORT_HOME/controller.txt" | cut -c1-320 | tail -35
  test ! -f "$SHORT_HOME/error" || cat "$SHORT_HOME/error"
  exit 1
fi
python evidence/scripts/images.py
python evidence/scripts/export.py
