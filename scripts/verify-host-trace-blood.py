#!/usr/bin/env python3
"""Blood checks observations of the actual Swift host policy, not a second fake engine.
Only 592 synthetic flags/observations are accepted; no device data enters the tool.
"""
from pathlib import Path
import argparse, os, subprocess, tempfile

p=argparse.ArgumentParser(); p.add_argument('--swiftc',default=os.getenv('SWIFTC','swiftc')); p.add_argument('--blood',default=os.getenv('BLOOD_BIN','blood')); p.add_argument('--mutations',action='store_true'); a=p.parse_args()
root=Path(__file__).resolve().parent.parent
owner=(root/'Shared/KeyboardInteractionPolicy.swift').read_text()
version=subprocess.check_output([a.blood,'--version'],text=True).strip()
if not version.startswith('blood 0.0.28 '): raise SystemExit('Unexpected Blood compiler: '+version)

def check(source, expected_pass):
    with tempfile.TemporaryDirectory(prefix='altcanto-host-blood-') as td:
        work=Path(td); (work/'owner.swift').write_text(source)
        subprocess.run([a.swiftc,'-module-cache-path',str(work/'swiftcache'),'-o',str(work/'observe'),str(work/'owner.swift'),str(root/'scripts/verify-host-trace.swift')],check=True)
        result=subprocess.check_output([str(work/'observe')],text=True)
        ids=set(); checks={'probe':[],'adopt':[],'read':[]}
        def boolean(n):
            if n not in (0,1): raise ValueError('not boolean')
            return 'true' if n else 'false'
        def bit(n,k):return boolean((n>>k)&1)
        for line in result.splitlines():
            kind,*fields=line.split('\t'); values=list(map(int,fields))
            if kind=='probe':
                i,actual=values; ident=(kind,i); assert 0<=i<16
                checks[kind].append(f'    assert probe({bit(i,0)}, {bit(i,1)}, {bit(i,3)}, {boolean(actual)})')
            elif kind=='adopt':
                i,j,v,actual=values; ident=(kind,i,j,v); assert 0<=i<16 and 0<=j<16
                # Flags represent capabilities: manual, append-only Latin, no autofill, untagged.
                loss_of_restriction=(i & 3) | ((~i)&12); live=(j&3)|((~j)&12)
                expands=boolean(int(bool(live & ~loss_of_restriction)))
                checks[kind].append(f'    assert adoption({expands}, {boolean(v)}, {boolean(actual)})')
            elif kind=='read':
                i,reads,shown=values; ident=(kind,i); assert 0<=i<64 and reads in (0,1)
                checks[kind].append(f'    assert diagnostic({bit(i,0)}, {bit(i,2)}, {bit(i,4)}, {boolean(reads)}, {boolean(shown)})')
            else: raise ValueError('unknown trace')
            if ident in ids: raise ValueError('duplicate trace observation')
            ids.add(ident)
        assert len(ids)==592 and {k:len(v) for k,v in checks.items()}=={'probe':16,'adopt':512,'read':64}
        (work/'package.blood').write_text('Package {\n name: "host_trace_gate"\n version: "0.1.0"\n caps: []\n}\n')
        contract='''namespace host_trace_gate
priv fn probe(manual: bool, latin: bool, tagged: bool, observed: bool) -> bool {
    observed == (!tagged && (manual || latin))
}
priv fn adoption(expands: bool, verified: bool, observed: bool) -> bool {
    observed == (!expands || verified)
}
priv fn diagnostic(cached: bool, live: bool, verified: bool, read: bool, shown: bool) -> bool {
    read == (cached && live && verified) && shown == read
}
'''
        for k,asserts in checks.items(): contract+=f'test "real Swift {k} observations" {{\n'+'\n'.join(asserts)+'\n}\n'
        (work/'main.blood').write_text(contract)
        outcome=subprocess.run([a.blood,'test','--offline','--engine','vm'],cwd=work,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        if expected_pass and outcome.returncode != 0: print(outcome.stdout); raise SystemExit('Host policy Blood check failed')
        if not expected_pass and outcome.returncode == 0: raise SystemExit('Unsafe Swift mutation survived')
        # A compiler/toolchain error is not proof of killed behavior.
        if not expected_pass and ('failed=0' in outcome.stdout or 'executed=3' not in outcome.stdout): print(outcome.stdout); raise SystemExit('Mutation failed without executing Blood test contract')
        print(('PASS real Swift: ' if expected_pass else 'PASS unsafe mutation rejected: ')+outcome.stdout.strip().splitlines()[-1])
check(owner,True)
if a.mutations:
    for old,new in [('return !expandsAccess || verifiedNonSecure','return true'),('!self.taggedField && (self.manual || self.explicitLatin)','(self.manual || self.explicitLatin)'),('guard verifiedNonSecure else { return .restrictedVerificationUnavailable }','guard true else { return .restrictedVerificationUnavailable }')]:
        assert old in owner, old
        check(owner.replace(old,new,1),False)
