"""Translates the app's creature shader from Metal to WebGL 2, so the landing page draws the same creature.

    shader.py CreatureShader.swift creature-shader.js
"""
import re
import sys

source = open(sys.argv[1]).read()
code = source.split('"""')[1]


def swap(old, new, count=1):
    """Fails when the app's shader has changed in a way this script does not know about."""
    global code
    if code.count(old) < count:
        sys.exit(f"shader.py: can't find {old!r}")
    code = code.replace(old, new)


# The creature's fields become uniforms.
fields = re.search(r"struct Plush \{(.*?)\};", code, re.S)
names = re.findall(r"^\s*(float\d?)\s+(\w+);", fields.group(1), re.M)
uniforms = "".join(f"uniform {kind.replace('float', 'vec') if kind[-1].isdigit() else kind} c_{name};\n" for kind, name in names)
code = code.replace(fields.group(0), "")
code = re.sub(r",? ?constant Plush &c(?: \[\[buffer\(0\)\]\])?", "", code)
code = re.sub(r"\bc\.(\w+)", r"c_\1", code)
code = re.sub(r", c\)", ")", code)
code = re.sub(r"\(c\)", "()", code)

# The page has its own vertex shader.
code = re.sub(r"vertex Corner.*?\n}\n", "", code, flags=re.S)
swap("fragment float4 plushFragment(Corner in [[stage_in]]) {", "out vec4 result;\nuniform int c_looks;\nvec4 creature(vec2 at) {")
swap("in.p - c_feet", "at - c_feet")
swap("for (int look = 0; look < 4; look++)", "for (int look = 0; look < c_looks; look++)")
swap("float2 aside = (float2(look & 1, look >> 1) * 0.5 - 0.25) / c_scale;",
     "float2 aside = (c_looks == 1 ? vec2(0) : c_looks == 2 ? vec2(float(look) * 0.5 - 0.25) : vec2(float(look & 1), float(look >> 1)) * 0.5 - 0.25) / c_scale;")
swap("return sum / 4;", "return sum / float(c_looks);")

# What Metal allows and WebGL does not
code = re.sub(r"\bstatic ", "", code)
code = re.sub(r"\bflat\b", "level", code)
code = re.sub(r"\batan2\(", "atan(", code)
swap("float3 n = 0, comb = 0, litAt = 1000;", "vec3 n = vec3(0), comb = vec3(0), litAt = vec3(1000);")
swap("float4 sum = 0;", "vec4 sum = vec4(0);")
swap("float3 color = 0;", "vec3 color = vec3(0);")
swap("float3 base = 0;", "vec3 base = vec3(0);")
swap("float u = i / 7.0;", "float u = float(i) / 7.0;")
swap("ear.z * 1.5), 0, float3(", "ear.z * 1.5), vec3(0), float3(")
swap("limb(level, 0, bend", "limb(level, vec3(0), bend")
code = re.sub(r"\bfloat([234])\b", r"vec\1", code)

# Whole numbers are floats, except where something is counted.
code = re.sub(r"(?<![\w.])(\d+)(?![\w.])", r"\1.0", code)
counted = r"(kind|outfit|i|j|look|layer|c_looks|outfit)"
code = re.sub(r"\bint (\w+) = (\d+)\.0", r"int \1 = \2", code)
code = re.sub(rf"\b{counted} (==|!=|<=|>=|<|>|&|>>) (\d+)\.0", r"\1 \2 \3", code)
code = re.sub(r"int\(c_kind \+ 0\.5\) == (\d)\.0", r"int(c_kind + 0.5) == \1", code)

shader = f"""#version 300 es
precision highp float;
precision highp int;
{uniforms}in vec2 at;
{code}
void main() {{ result = creature(at); }}
"""
shader = "\n".join(line for line in shader.splitlines() if line.strip())
if "`" in shader or "${" in shader:
    sys.exit("shader.py: the shader can't be put in a JavaScript string")
with open(sys.argv[2], "w") as file:
    file.write("// Made by scripts/site/make.sh from Sources/StickyNotesMCP/CreatureShader.swift. Do not edit.\n")
    file.write("export const creatureShader = `" + shader + "`;\n")
