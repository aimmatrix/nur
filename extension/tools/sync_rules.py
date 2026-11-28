#!/usr/bin/env python3
"""Copies the keyword lists from Sources/NurShield/ShieldRules.swift into extension/rules.js
(between the GENERATED markers). Run after editing the Swift lists:  python3 extension/tools/sync_rules.py"""
import os
import re,json,sys
root=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
s=open(root+'/Sources/NurShield/ShieldRules.swift').read()
def L(body): return json.loads('['+re.sub(r',\s*$','',body.strip())+']')
def arr(name):
    m=re.search(name+r'\s*=\s*PhraseMatcher\(\[(.*?)\]\)',s,re.S); return L(m.group(1))
def cat(c):
    m=re.search(r'\.'+c+r': CategoryRules\(\s*strong: PhraseMatcher\(\[(.*?)\]\),\s*weak: PhraseMatcher\(\[(.*?)\]\)\)',s,re.S)
    return L(m.group(1)),L(m.group(2))
def q(w): return json.dumps(w) if "'" in w else "'"+w+"'"
def fmt(lst,ind):
    out=[];line=ind
    for w in lst:
        t=q(w)+', '
        if len(line)+len(t)>118: out.append(line.rstrip()); line=ind
        line+=t
    out.append(line.rstrip().rstrip(','))
    return '\n'.join(out)
out='// ---- GENERATED from Sources/NurShield/ShieldRules.swift (extension/tools/sync_rules.py) ----\nconst RULES = {\n'
for c in ['sexual','violence','gambling','drugs','profanity','horror','dating','music']:
    st,wk=cat(c)
    out+=f'  {c}: {{\n    strong: [\n{fmt(st,"      ")}],\n    weak: [\n{fmt(wk,"      ")}],\n  }},\n'
out+='};\n'
for js,sw in [('MUSIC_EXEMPT','musicExempt'),('GORE_SEEKING','goreSeeking'),('NEWS_CHANNELS','newsChannels'),('NEWS_CUES','newsCues'),('DISTRESSING','distressing'),('FOOTAGE_WORDS','footageWords')]:
    out+=f'const {js} = [\n{fmt(arr(sw),"  ")}];\n'
out+='// ---- END GENERATED ----\n'

p = os.path.join(root, 'extension', 'rules.js')
js = open(p).read()
start = js.index('// ---- GENERATED')
end = js.index('// ---- END GENERATED ----\n') + len('// ---- END GENERATED ----\n')
open(p, 'w').write(js[:start] + out + js[end:])
print('rules.js lists synced from ShieldRules.swift')
