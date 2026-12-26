from roster import HERE,IDS
from manifests import manifest
import json
audit=json.loads((HERE/'audit.json').read_text())
data=[dict(manifest(j),qa=audit[i]) for j,i in enumerate(IDS)]
(HERE/'review_all_characters.html').write_text((HERE/'viewer.html').read_text(encoding='utf8').replace('/*packs*/',json.dumps(data,ensure_ascii=False)),encoding='utf8')
