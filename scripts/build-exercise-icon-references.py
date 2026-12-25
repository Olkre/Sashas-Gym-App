from PIL import Image
from pathlib import Path
import base64, io, json
root=Path(__file__).resolve().parents[1]
refs=[]
for name in ['hammer-curl','cable-row','leg-extension']:
    im=Image.open(root/f'ios-legacy/SGym/DesignAssets/GeneratedExerciseIcons/{name}.png').convert('RGB')
    im.thumbnail((384,384))
    out=io.BytesIO(); im.save(out,format='PNG',optimize=True)
    refs.append({'name':name,'base64':base64.b64encode(out.getvalue()).decode()})
(root/'convex/lib/exerciseIconReferences.ts').write_text('// Style references resized from the existing native exercise artwork.\n// Regenerate with scripts/build-exercise-icon-references.py.\nexport const exerciseIconReferences = '+json.dumps(refs, separators=(',',':'))+' as const;\n')
