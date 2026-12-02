"""Generate PDFs without dependencies or company artwork."""
from pathlib import Path
import sys

BASE = Path(sys.argv[1])
BASE.mkdir(parents=True, exist_ok=True)

def write_pdf(name, objects):
    output = bytearray(b"%PDF-1.6\n")
    offsets = []
    for index, content in enumerate(objects, 1):
        offsets.append(len(output))
        output.extend(f"{index} 0 obj\n".encode() + content + b"\nendobj\n")
    xref = len(output)
    output.extend(f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode())
    for offset in offsets:
        output.extend(f"{offset:010d} 00000 n \n".encode())
    output.extend(f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode())
    (BASE / name).write_bytes(output)

def stream(content):
    return b"<< /Length %d >>\nstream\n" % len(content) + content + b"\nendstream"

write_pdf("cartaz português.ai", [
    b"<< /Type /Catalog /Pages 2 0 R >>",
    b"<< /Type /Pages /Count 3 /Kids [3 0 R 4 0 R 5 0 R] /MediaBox [0 0 288 432] >>",
    b"<< /Type /Page /Parent 2 0 R /Contents 6 0 R >>",
    b"<< /Type /Page /Parent 2 0 R /CropBox [12 24 240 360] /Rotate 90 /UserUnit 2 /Contents 6 0 R >>",
    b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 720 360] /Resources << /ExtGState << /GS 7 0 R >> >> /Contents 8 0 R >>",
    stream(b"0.9 0.1 0 0 k 24 24 240 240 re f 0.2 w 0 0 m 288 288 l S"),
    b"<< /Type /ExtGState /ca 0.5 >>",
    stream(b"0 0 1 0 k 0 0 500 300 re f /GS gs 0 0 1 rg 200 50 500 300 re f"),
])
write_pdf("missing.pdf", [
    b"<< /Type /Catalog /Pages 2 0 R >>",
    b"<< /Type /Pages /Count 1 /Kids [3 0 R] /MediaBox [0 0 144 144] >>",
    b"<< /Type /Page /Parent 2 0 R /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
    b"<< /Type /Font /Subtype /Type1 /BaseFont /InexistentFixtureFont >>",
    stream(b"BT /F1 14 Tf 10 30 Td (missing) Tj ET"),
])
write_pdf("small.pdf", [
    b"<< /Type /Catalog /Pages 2 0 R >>",
    b"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
    b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 144 144] /Contents 4 0 R >>",
    stream(b"0 0 1 0 k 0 0 144 144 re f"),
])
(BASE / "broken.pdf").write_bytes(b"%PDF-1.6\nbroken!")
(BASE / "fake.pdf").write_bytes(b"This is not a PDF")
(BASE / "legacy.eps").write_text(
    "%!PS-Adobe-3.0 EPSF-3.0\n%%BoundingBox: 20 30 164 246\n%%EndComments\n"
    "0 1 0 0 setcmykcolor 20 30 144 216 rectfill\nshowpage\n%%EOF\n",
    encoding="ascii",
)
write_pdf("large.pdf", [
    b"<< /Type /Catalog /Pages 2 0 R >>",
    b"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
    b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 5670 2835] /Contents 4 0 R >>",
    stream(b"0.22 0.4 0 0.1 k 0 0 5670 2835 re f 1 0 0 0 k 0.2 w 0 0 m 5670 2835 l S"),
])
write_pdf("separation.pdf", [
    b"<< /Type /Catalog /Pages 2 0 R >>",
    b"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
    b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 144 144] /Resources << /ColorSpace << /Spot [/Separation /CutContour /DeviceCMYK 5 0 R] >> /Shading << /Grad 6 0 R >> >> /Contents 4 0 R >>",
    stream(b"/Grad sh /Spot CS 1 SCN 0.3 w 1 1 142 142 re S"),
    b"<< /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [0 1 0 0] /N 1 >>",
    b"<< /ShadingType 2 /ColorSpace /DeviceCMYK /Coords [0 0 144 144] /Function 5 0 R /Extend [true true] >>",
])
(BASE / "embedded-font.ps").write_text(
    "%!PS\n<< /PageSize [288 216] >> setpagedevice\n"
    "/Helvetica findfont dup length dict begin {1 index /FID ne {def} {pop pop} ifelse} forall "
    "/Encoding ISOLatin1Encoding def currentdict end /FixtureFont exch definefont pop\n"
    "/FixtureFont findfont 8 scalefont setfont 30 100 moveto "
    "(Impress\\343o, edi\\347\\343o, a\\347\\372car, 23\\260C, 1\\2672) show "
    "0.2 setlinewidth 30 94 moveto 140 94 lineto stroke\nshowpage\n",
    encoding="ascii",
)
