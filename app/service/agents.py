"""Locate user-installed assistants and invoke their single-turn modes directly."""
import os
from pathlib import Path
import shutil
import subprocess

PROVIDERS=('codex','claude','dsh')
BUNDLED={
    'codex':('ChatGPT.app/Contents/Resources/codex-cli/bin/codex','Codex.app/Contents/Resources/codex'),
    'dsh':('DeepSeek Harness.app/Contents/Resources/runtime/cli/bin/dsh',)
}

def locate(name):
    if name not in PROVIDERS:raise ValueError('Choose an assistant.')
    home=Path.home()
    paths=[home/'.local/bin',Path('/opt/homebrew/bin'),Path('/usr/local/bin'),home/'.volta/bin',home/'.npm-global/bin']
    paths.extend(sorted((home/'.nvm/versions/node').glob('v*/bin'),reverse=True))
    candidates=[d/name for d in paths]
    candidates.extend(d/item for item in BUNDLED.get(name,()) for d in (home/'Applications',Path('/Applications')))
    found=shutil.which(name)
    if found and Path(found).is_absolute():candidates.append(Path(found))
    return next((p for p in candidates if p.is_file() and os.access(p,os.X_OK)),None)

def environment(binary):
    env=os.environ.copy()
    env['PATH']=os.pathsep.join([str(binary.parent),'/usr/bin','/bin','/usr/sbin','/sbin','/opt/homebrew/bin','/usr/local/bin',env.get('PATH','')])
    return env

def detect():
    return {name:bool(locate(name)) for name in PROVIDERS}

def command(name):
    binary=locate(name)
    if not binary:raise ValueError('Assistant not found. Check Settings.')
    if name=='codex':
        args=['exec','--ephemeral','--skip-git-repo-check','--ignore-user-config',
              '--sandbox','read-only','--color','never','-c','web_search="disabled"','-c','model_reasoning_effort="low"']
        for feature in ('shell_tool','apps','hooks','multi_agent','in_app_browser'):
            args+=['--disable',feature]
        args+=['-']
    elif name=='claude':
        args=['-p','--safe-mode','--tools','','--strict-mcp-config','--no-session-persistence','--output-format','text']
    else:
        args=['--profile','headless','--patch',str(Path(__file__).with_name('tutor.yml')),
              '--permission-mode','read-only','--approval-policy','never','-']
    return [str(binary),*args],environment(binary)

def check(name):
    binary=locate(name)
    if not binary:return 'missing'
    args={'codex':['login','status'],'claude':['auth','status','--json'],'dsh':['headless','--help']}
    try:
        result=subprocess.run([str(binary),*args[name]],cwd='/',env=environment(binary),stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=5)
    except (OSError,subprocess.TimeoutExpired):return 'unverified'
    if result.returncode:
        return 'unverified' if name=='dsh' else 'login'
    if name=='dsh':return 'detected'
    if name=='claude':
        import json
        try:
            if not json.loads(result.stdout).get('loggedIn'):return 'login'
        except (ValueError,AttributeError):return 'unverified'
    return 'signed'

def failure(out,err):
    message=(out+' '+err).lower()
    if any(s in message for s in ('missing_credential','unauthorized','not logged in','sign in','login required','authentication','401','/login')):
        return 'Sign in to your assistant, then try again.'
    if any(s in message for s in ('balance','quota','rate limit','billing','insufficient','usage limit')):
        return 'Check your assistant’s usage limit or balance.'
    if any(s in message for s in ('unexpected argument','unknown option','unrecognized','unknown feature')):
        return 'Update your assistant and try again.'
    return 'No reply. Check your connection and assistant settings.'
