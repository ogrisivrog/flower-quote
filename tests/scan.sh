#!/usr/bin/env bash
set -euo pipefail
mkdir -p reports
# Resolve the runtime tree separately from the shaded jar.
mvn -B -ntp dependency:tree -Dscope=runtime -DoutputFile=reports/runtime.txt
mvn -B -ntp org.cyclonedx:cyclonedx-maven-plugin:2.9.1:makeBom -DoutputFormat=json
cp target/bom.json reports/bom.json
trivy=(docker run --rm -v "$PWD:/src:ro" -v "$PWD/reports:/out" -v flower-scan-cache:/root/.cache/ aquasec/trivy:0.69.2)
"${trivy[@]}" fs --scanners secret --skip-dirs /src/reports --skip-dirs /src/target \
  --format json --output /out/secrets.json --exit-code 1 /src
"${trivy[@]}" sbom --list-all-pkgs --severity HIGH,CRITICAL --ignore-unfixed \
  --format json --output /out/dependencies.json --exit-code 1 /out/bom.json
python3 -c 'import json; data=json.load(open("reports/dependencies.json")); assert {"jackson-core","jackson-databind","jackson-annotations"} <= {p["Name"].split(":")[-1] for r in data["Results"] for p in r.get("Packages",[])}'
if [[ -n "${IMAGE:-}" ]]; then
  docker save "$IMAGE" -o reports/image.tar
  trap 'rm -f reports/image.tar' EXIT
  "${trivy[@]}" image --input /out/image.tar --scanners vuln --severity HIGH,CRITICAL \
    --format json --output /out/image.json
fi
