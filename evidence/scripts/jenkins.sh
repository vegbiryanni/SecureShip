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
docker pull jenkins/jenkins:lts-jdk21
cid=$(docker create --entrypoint jenkins-plugin-cli jenkins/jenkins:lts-jdk21 --plugins workflow-aggregator timestamper ws-cleanup git)
docker start -a "$cid" > "$SHORT_HOME/plugins.txt" || { tail -20 "$SHORT_HOME/plugins.txt"; exit 1; }
docker cp "$cid:/usr/share/jenkins/jenkins.war" "$SHORT_HOME/jenkins.war"
docker cp "$cid:/usr/share/jenkins/ref/plugins" "$JENKINS_HOME/"
docker rm "$cid" >/dev/null
java -jar "$SHORT_HOME/jenkins.war" --version
java -Djenkins.install.runSetupWizard=false -Djava.awt.headless=true -jar "$SHORT_HOME/jenkins.war" --httpListenAddress=127.0.0.1 --httpPort=18888 > "$SHORT_HOME/controller.txt" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for i in $(seq 1 240); do
  if test -f "$SHORT_HOME/finished"; then break; fi
  if ! kill -0 "$pid" || test -f "$SHORT_HOME/error"; then break; fi
  sleep 4
done
for f in "$CAPTURE"/*.txt; do test -f "$f" && cat "$f"; done
if ! test -f "$SHORT_HOME/finished"; then
  grep -Ei 'Exception|error|failure|SEVERE|failed' "$SHORT_HOME/controller.txt" | tail -25
  exit 1
fi
python evidence/scripts/images.py
