from pathlib import Path
import hashlib, json, re, random
from xml.etree import ElementTree as ET

root = Path(__file__).parent / "fixture"
base = root / "CPO17Fixture.rws"
raw = base.read_bytes()
def sha(data):
    return hashlib.sha256(data).hexdigest().upper()
assert sha(raw) == "E2DA9CB5CE6F8B7505AB715E1C3E99790127972FCEA7152D77E45C325FD7C1CB"
pattern = re.compile(rb'<thing Class="Blueprint_Build">\s*<def>Blueprint_GT_SoilTilled</def>.*?</thing>', re.S)
matches = list(pattern.finditer(raw))
assert len(matches) == 7128
order = list(range(len(matches)))
random.Random(5026).shuffle(order)
rank = {index: n for n,index in enumerate(order)}
fixtures = {}
for name, count, mixed, one in [('large',7128,False,False),('none',0,False,False),('small',64,False,False),('medium',1024,False,False),('mixed',1024,True,False),('one-builder',1024,False,True)]:
    sequence = iter(range(len(matches)))
    def edit(match):
        n = rank[next(sequence)]
        if n >= count:
            return b''
        thing = match[0]
        if mixed and n % 4 == 0:
            definition = [b'Wall', b'Door', b'DiningChair'][n // 4 % 3]
            thing = thing.replace(b'Blueprint_GT_SoilTilled', b'Blueprint_'+definition).replace(b'</thing>',b'<stuffToUse>WoodLog</stuffToUse></thing>')
        return thing
    data = pattern.sub(edit,raw) if count < len(matches) or mixed else raw
    if one:
        tree = ET.fromstring(data)
        enabled = [pawn for pawn in tree.findall('game/maps/li/things/thing') if pawn.findtext('def')=='Human' and pawn.findall('workSettings/priorities/vals/li')[9].text!='0']
        assert len(enabled)==7
        for pawn in enabled[1:]:
            pawn.findall('workSettings/priorities/vals/li')[9].text='0'
        data = ET.tostring(tree,encoding='utf-8',xml_declaration=True)
    nodes = ET.fromstring(data).findall('game/maps/li/things/thing')
    counts = {}
    for node in nodes:
        definition=node.findtext('def','')
        if definition.startswith('Blueprint_'):
            counts[definition]=counts.get(definition,0)+1
    assert sum(counts.values()) == count
    path = base if name=='large' else root / ('CpoStudy_'+name+('_wood' if mixed else '')+'.rws')
    if path.exists():
        assert path.read_bytes()==data
    else:
        path.write_bytes(data)
    fixtures[name] = dict(path=str(path),sha=sha(data),counts=counts)
(root/'study-fixtures.json').write_text(json.dumps(fixtures,indent=2))
