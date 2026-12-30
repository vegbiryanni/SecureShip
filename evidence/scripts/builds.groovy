import jenkins.model.Jenkins
import hudson.security.*
import hudson.plugins.git.GitSCM
import hudson.plugins.git.BranchSpec
import org.jenkinsci.plugins.workflow.job.WorkflowJob
import org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition
import groovy.json.JsonOutput
import java.nio.file.Files
import java.nio.file.Paths

def j = Jenkins.get()
def realm = new HudsonPrivateSecurityRealm(false)
realm.createAccount('review', System.getenv('JENKINS_ADMIN_PASSWORD'))
j.setSecurityRealm(realm)
def policy = new FullControlOnceLoggedInAuthorizationStrategy()
policy.setAllowAnonymousRead(false)
j.setAuthorizationStrategy(policy)
j.setLabelString('secureship-unprivileged')
j.setNumExecutors(2)
j.save()
def ref = System.getenv('SOURCE_SHA')
def out = new File(System.getenv('CAPTURE'))
def root = new File(System.getenv('SHORT_HOME'))
def job = j.createProject(WorkflowJob, 'SecureShip-review')
def scm = new GitSCM('https://github.com/vegbiryanni/SecureShip.git')
scm.setBranches([new BranchSpec(ref)])
job.setDefinition(new CpsScmFlowDefinition(scm, 'Jenkinsfile'))
job.save()
Thread.start {
  try {
    def results = []
    ['rejected','accepted'].each { kind ->
      if(kind == 'accepted') {
        def tools = Paths.get(System.getenv('TOOLS'))
        Files.delete(tools.resolve('terraform'))
        Files.createSymbolicLink(tools.resolve('terraform'),tools.resolve('terraform-1.16.5'))
      }
      def run = job.scheduleBuild2(0).get()
      def lines = run.getLog(3000).collect { it.replaceAll(/\u001B\[[;\d]*m/, '') }
      def keep = lines.findAll { it =~ /(Checking out Revision|\[Pipeline\] \{ \(|Terraform version mismatch|Terraform 1\.16|Terraform v|TFLint version|Version: 0\.|Success!|Passed checks:|skipped due to when conditional|Archiving artifacts|Finished:|ERROR: script returned exit code|Stashed [0-9]+ file)/ }
      new File(out, kind+'.txt').text = keep.join('\n')+'\n'
      def artifacts = run.artifacts.collect { it.relativePath }
      results << [job:job.name, number:run.number, started:run.getTime().toInstant().toString(), duration_ms:run.duration, result:run.result.toString(), source:ref, artifacts:artifacts, jenkins:Jenkins.VERSION]
      new File(out,'builds.json').text=JsonOutput.prettyPrint(JsonOutput.toJson(results))
      if (kind=='rejected') {
        assert run.result.toString()=='FAILURE'
        assert lines.any { it.contains('Terraform version mismatch: expected 1.16.5, found 1.16.4') }
        assert artifacts.isEmpty()
      } else {
        assert run.result.toString()=='SUCCESS'
        assert artifacts.contains('sbom.cdx.json')
        assert new File(run.rootDir,'archive/image-tag.txt').text.trim()==ref
        new File(out,'sbom.cdx.json').bytes=new File(run.rootDir,'archive/sbom.cdx.json').bytes
        new File(out,'image-digest.txt').text=new File(run.rootDir,'archive/image-digest.txt').text
      }
    }
    new File(root,'finished').text='done'
  } catch(Throwable t) {
    t.printStackTrace()
    new File(root,'error').text=t.class.name
  }
}
