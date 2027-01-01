"""Run from jenkins.sh after archive checks. Uses Dockerfile, app/ and nginx.conf."""
import datetime, json, os, pathlib, subprocess, time, urllib.request
from collections import Counter
P=pathlib.Path
out=P(os.environ['CAPTURE'])
def run(*a):
    return subprocess.check_output(a,text=True).strip()
def save(name,obj):
    (out/name).write_text(json.dumps(obj,indent=2)+'\n')
    print(name,json.dumps(obj)[:600])
sha=os.environ['SOURCE_SHA']
tag='secureship:'+sha
assert run('docker','image','inspect','-f','{{.Id}}',tag)==(out/'image-digest.txt').read_text().strip()
container=run('docker','run','-d','--rm','-p','127.0.0.1:19080:8080',tag)
try:
    for _ in range(60):
        health=run('docker','inspect','-f','{{.State.Health.Status}}',container)
        if health=='healthy': break
        time.sleep(1)
    uid=int(run('docker','exec',container,'id','-u'))
    with urllib.request.urlopen('http://127.0.0.1:19080/',timeout=5) as r:
        status=r.status
        match=r.read()==P('app/index.html').read_bytes()
    save('health.json',dict(time=datetime.datetime.now(datetime.timezone.utc).isoformat(),commit=sha,health=health,uid=uid,http=status,content_matches=match))
    assert health=='healthy' and uid==101 and status==200 and match
finally:
    subprocess.run(['docker','stop',container],check=True)
before='1daba2430d4eb577879feb82273654320d267ee4'
prior=P(os.environ['RUNNER_TEMP'])/'Dockerfile.before'
prior.write_text(run('git','show',before+':Dockerfile')+'\n')
subprocess.run(['docker','build','-f',str(prior),'-t','secureship:before','.'],check=True)
summary={}
for key,image in [('before','secureship:before'),('after',tag)]:
    raw=json.loads(run('trivy','image','--skip-db-update','--no-progress','--scanners','vuln,misconfig','--severity','HIGH,CRITICAL','--format','json',image))
    rows=[]
    for result in raw.get('Results',[]):
        for item in result.get('Vulnerabilities',[]):
            rows.append({k:item.get(k) for k in ('VulnerabilityID','PkgName','InstalledVersion','FixedVersion','Severity')})
        for item in result.get('Misconfigurations',[]):
            rows.append({k:item.get(k) for k in ('ID','Title','Severity')})
    summary[key]=len(rows)
    save(key+'.json',dict(dockerfile_commit=before if key=='before' else sha,image=raw['Metadata']['ImageID'],created=raw['CreatedAt'],trivy=raw['Trivy'],severity=Counter(x['Severity'] for x in rows),findings=rows))
print('Gate comparison',summary)
print(run('trivy','--version'))
assert summary['after']==0
